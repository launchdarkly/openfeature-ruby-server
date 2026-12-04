# frozen_string_literal: true

require "ldclient-rb/integrations/test_data_v2"

#
# An indefinite wait in init, driven by real LaunchDarkly data sources.
#
RSpec.describe LaunchDarkly::OpenFeature::Provider do
  let(:evaluation_context) { OpenFeature::SDK::EvaluationContext.new(key: "user-key") }
  let(:providers) { [] }

  # A data source which reports nothing until the test tells it to. Like a custom data source, it does not report OFF
  # when it is stopped.
  let(:manual_data_source) do
    Class.new do
      attr_writer :sink

      def start
        Concurrent::Event.new
      end

      def stop; end

      def initialized?
        @initialized == true
      end

      def init_without_status
        @sink.init({})
        @initialized = true
      end

      def become_valid
        init_without_status
        @sink.update_status(LaunchDarkly::Interfaces::DataSource::Status::VALID, nil)
      end
    end.new
  end

  # An FDv2 initializer which returns a fixed result.
  def fdv2_initializer(result)
    initializer = Object.new
    initializer.define_singleton_method(:name) { "fixed" }
    initializer.define_singleton_method(:fetch) do |_selector_store|
      LaunchDarkly::Interfaces::DataSystem::FetchResult.new(result: result)
    end
    initializer.define_singleton_method(:stop) {}
    builder = Object.new
    builder.define_singleton_method(:build) { |_sdk_key, _config| initializer }
    builder
  end

  def fdv2_basis_without_selector
    change_set = LaunchDarkly::Interfaces::DataSystem::ChangeSet.new(
      intent_code: LaunchDarkly::Interfaces::DataSystem::IntentCode::TRANSFER_FULL,
      changes: [],
      selector: LaunchDarkly::Interfaces::DataSystem::Selector.no_selector
    )
    LaunchDarkly::Result.success(LaunchDarkly::Interfaces::DataSystem::Basis.new(change_set: change_set, persist: false))
  end

  def indefinite_provider(config)
    provider = described_class.new("example-key", config, described_class::WAIT_INDEFINITELY)
    providers << provider
    provider
  end

  def manual_provider
    source = manual_data_source
    config = LaunchDarkly::Config.new(
      send_events: false,
      data_source: lambda { |_sdk_key, config|
        source.sink = config.data_source_update_sink
        source
      }
    )
    indefinite_provider(config)
  end

  def fdv2_provider(data_system_config)
    indefinite_provider(LaunchDarkly::Config.new(send_events: false, data_system_config: data_system_config))
  end

  def start_init(provider)
    thread = Thread.new { provider.init(evaluation_context) }
    thread.report_on_exception = false
    thread
  end

  def wait_until_blocked(thread)
    deadline = Time.now + 5
    sleep(0.01) until thread.status == "sleep" || !thread.alive? || Time.now > deadline
    sleep(0.1)
    expect(thread).to be_alive
  end

  after do
    providers.each(&:shutdown)
  end

  it "waits until the data source becomes valid" do
    provider = manual_provider
    init = start_init(provider)

    wait_until_blocked(init)
    manual_data_source.become_valid

    expect(init.join(5)).not_to be_nil
  end

  it "succeeds when the client becomes initialized without the data source reporting valid" do
    provider = manual_provider
    init = start_init(provider)

    wait_until_blocked(init)
    manual_data_source.init_without_status

    expect(init.join(5)).not_to be_nil
  end

  it "is released by shutdown when the data source does not report it is off" do
    provider = manual_provider
    init = start_init(provider)

    wait_until_blocked(init)
    provider.shutdown

    expect { init.join(5) }.to raise_error(/shut down/)
  end

  it "emits status changes after an interrupted wait" do
    provider = manual_provider
    emitted = Queue.new
    allow(provider).to receive(:emit_event) { |event, **| emitted << event }

    expect { Timeout.timeout(0.2) { provider.init(evaluation_context) } }.to raise_error(Timeout::Error)
    manual_data_source.become_valid

    expect(emitted.pop(timeout: 5)).to eq(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
  end

  it "records an interrupted wait as an error even when the client has initialized" do
    provider = manual_provider
    allow(provider).to receive(:emit_event)
    allow(provider).to receive(:wait_for_data_source_outcome) do
      manual_data_source.init_without_status
      raise Timeout::Error
    end

    expect { provider.init(evaluation_context) }.to raise_error(Timeout::Error)
    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)

    expect(provider).to have_received(:emit_event).with(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
  end

  it "raises without waiting when the provider was already shut down" do
    provider = manual_provider
    provider.shutdown

    expect { Timeout.timeout(5) { provider.init(evaluation_context) } }.to raise_error(/shut down/)
  end

  it "succeeds with an FDv2 initializer" do
    td = LaunchDarkly::Integrations::TestDataV2.data_source
    provider = fdv2_provider(LaunchDarkly::DataSystem.custom.initializers([td.test_data_ds_builder]).build)

    expect { Timeout.timeout(5) { provider.init(evaluation_context) } }.not_to raise_error
  end

  it "succeeds when an FDv2 initializer initializes the client without the data source reporting valid" do
    provider = fdv2_provider(LaunchDarkly::DataSystem.custom.initializers([fdv2_initializer(fdv2_basis_without_selector)]).build)

    expect { Timeout.timeout(5) { provider.init(evaluation_context) } }.not_to raise_error
    expect(provider.client.data_source_status_provider.status.state).to eq(LaunchDarkly::Interfaces::DataSource::Status::INITIALIZING)
  end

  it "is released by shutdown when only FDv2 initializers are configured and they fail" do
    provider = fdv2_provider(LaunchDarkly::DataSystem.custom.initializers([fdv2_initializer(LaunchDarkly::Result.fail("no data"))]).build)
    init = start_init(provider)

    wait_until_blocked(init)
    provider.shutdown

    expect { init.join(5) }.to raise_error(/shut down/)
  end
end
