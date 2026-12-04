# frozen_string_literal: true

require 'ldclient-rb'
require 'open_feature/sdk'

module LaunchDarkly
  module OpenFeature
    class Provider
      include ::OpenFeature::SDK::Provider::EventEmitter

      #
      # Retrieve metadata information describing this provider.
      #
      # @return [::OpenFeature::SDK::Provider::ProviderMetadata]
      #
      attr_reader :metadata

      #
      # Access the underlying LaunchDarky client instance backing this provider.
      #
      # This is useful for accessing additional functionality not exposed by the provider.
      #
      # @return [LaunchDarkly::LDClient]
      #
      attr_reader :client

      NUMERIC_TYPES = %i[integer float number].freeze
      private_constant :NUMERIC_TYPES

      WRAPPER_NAME = "open-feature-ruby-server"
      private_constant :WRAPPER_NAME

      #
      # A wait time which asks the provider to wait for the LaunchDarkly client to initialize without a deadline.
      #
      WAIT_INDEFINITELY = Float::INFINITY

      INITIALIZED_CHECK_INTERVAL_SECONDS = 1
      private_constant :INITIALIZED_CHECK_INTERVAL_SECONDS

      #
      # @param sdk_key [String]
      # @param config [LaunchDarkly::Config]
      # @param wait_for_seconds [Float] the number of seconds to wait for the client to become ready, or
      #   {WAIT_INDEFINITELY} to wait for it without a deadline
      #
      def initialize(sdk_key, config = LaunchDarkly::Config.default, wait_for_seconds = 5)
        @wait_indefinitely = wait_for_seconds == WAIT_INDEFINITELY

        # The LaunchDarkly client has no indefinite wait time, so init waits instead of the constructor.
        client_wait_for_seconds = @wait_indefinitely ? 0 : wait_for_seconds
        @client = LaunchDarkly::LDClient.new(sdk_key, config.with_wrapper_information(WRAPPER_NAME, VERSION), client_wait_for_seconds)

        @status_lock = Mutex.new
        @status_event = nil
        @initialization_complete = false
        @initialization_wait = nil
        @shut_down = false
        @logger = config.logger
        @context_converter = Impl::EvaluationContextConverter.new(config.logger)
        @details_converter = Impl::ResolutionDetailsConverter.new

        @metadata = ::OpenFeature::SDK::Provider::ProviderMetadata.new(name: "launchdarkly-openfeature-server").freeze

        @status_listener = Impl::DataSourceStatusListener.new(self)
        @flag_change_listener = Impl::FlagChangeListener.new(self)

        @client.data_source_status_provider.add_listener(@status_listener)
        @client.flag_tracker.add_listener(@flag_change_listener)
      end

      #
      # Called by the OpenFeature SDK when this provider is set.
      #
      # A wait time has already been applied by the LaunchDarkly client constructor, so this reports whether that
      # succeeded. {WAIT_INDEFINITELY} asks for no deadline, so this waits for the data source to become valid or to fail
      # permanently.
      #
      # @param _evaluation_context [::OpenFeature::SDK::EvaluationContext, nil]
      #
      # @return [void]
      #
      def init(_evaluation_context = nil)
        waited = false
        begin
          wait_for_data_source_outcome if @wait_indefinitely
          waited = true
        ensure
          # An interrupted wait raises, which the OpenFeature SDK reports as an error, so later status changes are still
          # emitted.
          record_initialization_outcome(interrupted: true) unless waited
        end

        initialized = record_initialization_outcome(interrupted: false)

        return if initialized

        status = @client.data_source_status_provider.status
        raise Impl.data_source_status_message(
          status,
          "the LaunchDarkly client was unable to initialize; the data source state is #{status.state}"
        )
      end

      #
      # @param interrupted [Boolean] whether init is raising before its outcome was decided
      #
      # @return [Boolean] whether initialization succeeded
      #
      private def record_initialization_outcome(interrupted:)
        @status_lock.synchronize do
          # Read under the lock, so a status change processed after this read is emitted rather than overwritten.
          initialized = !interrupted && @client.initialized?

          # The OpenFeature SDK emits its own event for the outcome of initialization, so the status is recorded
          # here without emitting an event.
          @status_event = if initialized
                            ::OpenFeature::SDK::ProviderEvent::PROVIDER_READY
                          else
                            ::OpenFeature::SDK::ProviderEvent::PROVIDER_ERROR
                          end
          @initialization_complete = true
          initialized
        end
      end

      #
      # Emit a provider event for a data source state change.
      #
      # A state which does not change the provider status is not emitted, and neither is the change which completes
      # initialization, because the OpenFeature SDK emits its own event for that one. Changes after initialization has
      # completed, including after it has failed, are emitted.
      #
      # @param event [String]
      # @param details [Hash]
      #
      # @return [void]
      #
      # @private
      #
      def emit_status_event(event, **details)
        @status_lock.synchronize do
          return if event == @status_event

          @status_event = event
          return unless @initialization_complete
        end

        emit_event(event, **details)
      end

      #
      # Called by the OpenFeature SDK when this provider is replaced or the SDK is shut down. The LaunchDarkly client
      # cannot be restarted, so a new provider instance is required afterward.
      #
      # An indefinite wait in {#init} is released, and {#init} then raises.
      #
      # @return [void]
      #
      def shutdown
        @status_lock.synchronize do
          @shut_down = true
          @initialization_wait&.close
        end

        @client.data_source_status_provider.remove_listener(@status_listener)
        @client.flag_tracker.remove_listener(@flag_change_listener)
        @client.close
      end

      def fetch_boolean_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:boolean, flag_key, default_value, evaluation_context)
      end

      def fetch_string_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:string, flag_key, default_value, evaluation_context)
      end

      def fetch_number_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:number, flag_key, default_value, evaluation_context)
      end

      def fetch_integer_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:integer, flag_key, default_value, evaluation_context)
      end

      def fetch_float_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:float, flag_key, default_value, evaluation_context)
      end

      def fetch_object_value(flag_key:, default_value:, evaluation_context: nil)
        resolve_value(:object, flag_key, default_value, evaluation_context)
      end

      #
      # Track a custom event, which can be used as a metric for an experiment.
      #
      # @param tracking_event_name [String]
      # @param evaluation_context [::OpenFeature::SDK::EvaluationContext, nil]
      # @param tracking_event_details [::OpenFeature::SDK::TrackingEventDetails, nil]
      #
      # @return [void]
      #
      def track(tracking_event_name, evaluation_context: nil, tracking_event_details: nil)
        if evaluation_context.nil?
          @logger.warn(
            "The track method was called without an evaluation context. No event will be sent to LaunchDarkly, " \
            "because a context is required to associate the event with."
          )
          return
        end

        ld_context = @context_converter.to_ld_context(evaluation_context)

        data = tracking_event_details&.fields
        data = nil if data.nil? || data.empty?

        @client.track(tracking_event_name, ld_context, data, tracking_event_details&.value)
      end

      #
      # @param flag_type [Symbol]
      # @param flag_key [String]
      # @param default_value [any]
      # @param evaluation_context [::OpenFeature::SDK::EvaluationContext, nil]
      #
      # @return [::OpenFeature::SDK::Provider::ResolutionDetails]
      #
      private def resolve_value(flag_type, flag_key, default_value, evaluation_context)
        if evaluation_context.nil?
          return ::OpenFeature::SDK::Provider::ResolutionDetails.new(
            value: default_value,
            reason: ::OpenFeature::SDK::Provider::Reason::ERROR,
            error_code: ::OpenFeature::SDK::Provider::ErrorCode::TARGETING_KEY_MISSING
          )
        end

        ld_context = @context_converter.to_ld_context(evaluation_context)
        evaluation_detail = @client.variation_detail(flag_key, ld_context, default_value)

        if flag_type == :boolean && ![true, false].include?(evaluation_detail.value)
          return mismatched_type_details(default_value)
        elsif flag_type == :string && !evaluation_detail.value.is_a?(String)
          return mismatched_type_details(default_value)
        elsif NUMERIC_TYPES.include?(flag_type) && !evaluation_detail.value.is_a?(Numeric)
          return mismatched_type_details(default_value)
        elsif flag_type == :object && !evaluation_detail.value.is_a?(Hash) && !evaluation_detail.value.is_a?(Array)
          return mismatched_type_details(default_value)
        end

        if flag_type == :integer
          evaluation_detail = LaunchDarkly::EvaluationDetail.new(
            evaluation_detail.value.to_i,
            evaluation_detail.variation_index,
            evaluation_detail.reason
          )
        elsif flag_type == :float
          evaluation_detail = LaunchDarkly::EvaluationDetail.new(
            evaluation_detail.value.to_f,
            evaluation_detail.variation_index,
            evaluation_detail.reason
          )
        end

        @details_converter.to_resolution_details(evaluation_detail)
      end

      #
      # Block until the client is initialized, the data source reports an outcome for the client's first connection
      # attempt, or the provider is shut down.
      #
      # @return [void]
      #
      private def wait_for_data_source_outcome
        outcome = Queue.new
        @status_lock.synchronize do
          outcome.close if @shut_down
          @initialization_wait = outcome
        end

        listener = Impl::DataSourceOutcomeListener.new(outcome)
        status_provider = @client.data_source_status_provider

        begin
          status_provider.add_listener(listener)

          # An outcome reached before the listener was added is not reported to it.
          listener.update(status_provider.status)

          # Some data sources initialize the client without reporting VALID, so initialization is also checked
          # periodically.
          until @client.initialized?
            break unless outcome.pop(timeout: INITIALIZED_CHECK_INTERVAL_SECONDS).nil?
            raise "the provider was shut down before the LaunchDarkly client initialized" if outcome.closed?
          end
        ensure
          status_provider.remove_listener(listener)
        end
      end

      #
      # @param default_value [any]
      #
      # @return [::OpenFeature::SDK::Provider::ResolutionDetails]
      #
      private def mismatched_type_details(default_value)
        ::OpenFeature::SDK::Provider::ResolutionDetails.new(
          value: default_value,
          reason: ::OpenFeature::SDK::Provider::Reason::ERROR,
          error_code: ::OpenFeature::SDK::Provider::ErrorCode::TYPE_MISMATCH
        )
      end
    end
  end
end
