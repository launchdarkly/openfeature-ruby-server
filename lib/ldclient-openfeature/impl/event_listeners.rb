# frozen_string_literal: true

require 'ldclient-rb'
require 'open_feature/sdk'

module LaunchDarkly
  module OpenFeature
    module Impl
      #
      # Describe a data source status, including its last error if there is one.
      #
      # @param status [LaunchDarkly::Interfaces::DataSource::Status]
      # @param description [String]
      #
      # @return [String]
      #
      def self.data_source_status_message(status, description)
        error = status.last_error
        return description if error.nil?

        "#{description}: #{error.kind} #{error.status_code} #{error.message}".strip
      end

      #
      # Translates LaunchDarkly data source status changes into OpenFeature provider events.
      #
      class DataSourceStatusListener
        #
        # @param provider [LaunchDarkly::OpenFeature::Provider]
        #
        def initialize(provider)
          @provider = provider
        end

        #
        # @param status [LaunchDarkly::Interfaces::DataSource::Status]
        #
        # @return [void]
        #
        def update(status)
          case status.state
          when ::LaunchDarkly::Interfaces::DataSource::Status::VALID
            @provider.emit_status_event(::OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
          when ::LaunchDarkly::Interfaces::DataSource::Status::INTERRUPTED
            @provider.emit_status_event(
              ::OpenFeature::SDK::ProviderEvent::PROVIDER_STALE,
              message: Impl.data_source_status_message(status, "the data source has been interrupted")
            )
          when ::LaunchDarkly::Interfaces::DataSource::Status::OFF
            @provider.emit_status_event(
              ::OpenFeature::SDK::ProviderEvent::PROVIDER_ERROR,
              error_code: ::OpenFeature::SDK::Provider::ErrorCode::GENERAL,
              message: Impl.data_source_status_message(status, "the data source has been permanently shut down")
            )
          end
        end
      end

      #
      # Reports the first data source state which decides the outcome of the client's initial connection attempt.
      #
      class DataSourceOutcomeListener
        #
        # @param outcome [Queue]
        #
        def initialize(outcome)
          @outcome = outcome
        end

        #
        # @param status [LaunchDarkly::Interfaces::DataSource::Status]
        #
        # @return [void]
        #
        def update(status)
          case status.state
          when ::LaunchDarkly::Interfaces::DataSource::Status::VALID,
            ::LaunchDarkly::Interfaces::DataSource::Status::OFF
            begin
              @outcome.push(status.state)
            rescue ClosedQueueError
              # The provider was shut down, so the outcome is no longer awaited.
            end
          end
        end
      end

      #
      # Translates LaunchDarkly flag change events into OpenFeature configuration changed events.
      #
      class FlagChangeListener
        #
        # @param provider [LaunchDarkly::OpenFeature::Provider]
        #
        def initialize(provider)
          @provider = provider
        end

        #
        # @param flag_change [LaunchDarkly::Interfaces::FlagChange]
        #
        # @return [void]
        #
        def update(flag_change)
          @provider.emit_event(
            ::OpenFeature::SDK::ProviderEvent::PROVIDER_CONFIGURATION_CHANGED,
            flags_changed: [flag_change.key]
          )
        end
      end
    end
  end
end
