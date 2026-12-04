# frozen_string_literal: true

RSpec.describe LaunchDarkly::OpenFeature::Provider do
  let(:td) {
    td = LaunchDarkly::Integrations::TestData.data_source
    td.update(td.flag("fallthrough-boolean").variation_for_all(true))
    td
  }
  let(:evaluation_context) { OpenFeature::SDK::EvaluationContext.new(key: "user-key") }
  let(:config) { LaunchDarkly::Config.new(data_source: td, send_events: false) }
  let(:provider) { described_class.new("example-key", config) }

  def data_source_status(state, error = nil)
    LaunchDarkly::Interfaces::DataSource::Status.new(state, Time.now, error)
  end

  it "metadata is set correctly" do
    expect(provider.metadata.name).to eq("launchdarkly-openfeature-server")
  end

  it "exposes the underlying LaunchDarkly client" do
    expect(provider.client).to be_a LaunchDarkly::LDClient
  end

  it "track sends a custom event for the provided context" do
    allow(provider.client).to receive(:track)

    provider.track("event-name", evaluation_context: evaluation_context)

    expect(provider.client).to have_received(:track).with("event-name", instance_of(LaunchDarkly::LDContext), nil, nil)
  end

  it "track includes event details" do
    details = OpenFeature::SDK::TrackingEventDetails.new(value: 3.14, category: "shopping")
    allow(provider.client).to receive(:track)

    provider.track("event-name", evaluation_context: evaluation_context, tracking_event_details: details)

    expect(provider.client).to have_received(:track).with("event-name", instance_of(LaunchDarkly::LDContext), { "category" => "shopping" }, 3.14)
  end

  it "track without a context does not send an event" do
    allow(provider.client).to receive(:track)

    provider.track("event-name")

    expect(provider.client).not_to have_received(:track)
  end

  it "init succeeds when the client is initialized" do
    expect { provider.init(evaluation_context) }.not_to raise_error
  end

  it "init raises when the client failed to initialize" do
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::OFF))
    allow(provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    expect { provider.init(evaluation_context) }.to raise_error(/unable to initialize/)
  end

  it "init without a deadline does not wait for a client which is already initialized" do
    indefinite_provider = described_class.new("example-key", config, described_class::WAIT_INDEFINITELY)

    expect { Timeout.timeout(5) { indefinite_provider.init(evaluation_context) } }.not_to raise_error
    expect(indefinite_provider.client.initialized?).to be(true)
  end

  it "an indefinite wait time does not make the client constructor wait" do
    allow(LaunchDarkly::LDClient).to receive(:new).and_call_original

    described_class.new("example-key", config, described_class::WAIT_INDEFINITELY)

    expect(LaunchDarkly::LDClient).to have_received(:new).with("example-key", anything, 0)
  end

  it "init without a deadline waits for a data source outcome which arrives later" do
    indefinite_provider = described_class.new("example-key", config, described_class::WAIT_INDEFINITELY)
    listeners = []
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::INITIALIZING))
    allow(status_provider).to receive(:add_listener) { |listener| listeners << listener }
    allow(status_provider).to receive(:remove_listener)
    allow(indefinite_provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    init = Thread.new { indefinite_provider.init(evaluation_context) }
    init.report_on_exception = false

    sleep(0.01) while listeners.empty? && init.alive?
    sleep(0.1)
    expect(init).to be_alive

    listeners.each { |listener| listener.update(data_source_status(LaunchDarkly::Interfaces::DataSource::Status::OFF)) }

    expect { init.join(5) }.to raise_error(/unable to initialize/)
  end

  it "init without a deadline does not wait for a data source which is already valid" do
    indefinite_provider = described_class.new("example-key", config, described_class::WAIT_INDEFINITELY)
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::VALID))
    allow(status_provider).to receive_messages(add_listener: nil, remove_listener: nil)
    allow(indefinite_provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    expect { Timeout.timeout(5) { indefinite_provider.init(evaluation_context) } }.to raise_error(/unable to initialize/)
    expect(status_provider).to have_received(:remove_listener)
  end

  it "init failure includes the last data source error" do
    error = LaunchDarkly::Interfaces::DataSource::ErrorInfo.new(
      LaunchDarkly::Interfaces::DataSource::ErrorInfo::ERROR_RESPONSE, 401, "invalid SDK key", Time.now
    )
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::OFF, error))
    allow(provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    expect { provider.init(evaluation_context) }.to raise_error(/data source state is off: error_response 401 invalid SDK key/)
  end

  it "a status change while init reads whether the client is initialized is emitted after initialization" do
    emitter = nil
    allow(provider.client).to receive(:initialized?) do
      emitter = Thread.new { provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_READY) }
      sleep(0.1)
      false
    end
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::INITIALIZING))
    allow(provider.client).to receive(:data_source_status_provider).and_return(status_provider)
    allow(provider).to receive(:emit_event)

    expect { provider.init(evaluation_context) }.to raise_error(/unable to initialize/)
    emitter.join

    expect(provider).to have_received(:emit_event).with(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
  end

  it "init with a wait time of zero does not wait" do
    zero_wait_provider = described_class.new("example-key", config, 0)
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::INITIALIZING))
    allow(status_provider).to receive(:add_listener)
    allow(zero_wait_provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    expect { zero_wait_provider.init(evaluation_context) }.to raise_error(/unable to initialize/)
    expect(status_provider).not_to have_received(:add_listener)
  end

  it "init with a wait time does not wait again" do
    wait_provider = described_class.new("example-key", config, 5)
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::INITIALIZING))
    allow(status_provider).to receive(:add_listener)
    allow(wait_provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)

    expect { wait_provider.init(evaluation_context) }.to raise_error(/unable to initialize/)
    expect(status_provider).not_to have_received(:add_listener)
  end

  it "a status change before initialization completes is not emitted" do
    allow(provider).to receive(:emit_event)

    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)

    expect(provider).not_to have_received(:emit_event)
  end

  it "a status change after initialization failed is emitted" do
    status_provider = double(status: data_source_status(LaunchDarkly::Interfaces::DataSource::Status::OFF))
    allow(provider.client).to receive_messages(initialized?: false, data_source_status_provider: status_provider)
    expect { provider.init(evaluation_context) }.to raise_error(/unable to initialize/)
    allow(provider).to receive(:emit_event)

    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)

    expect(provider).to have_received(:emit_event).with(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
  end

  it "a status which does not change is not emitted" do
    provider.init(evaluation_context)
    allow(provider).to receive(:emit_event)

    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_READY)
    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_STALE, message: "interrupted")
    provider.emit_status_event(OpenFeature::SDK::ProviderEvent::PROVIDER_STALE, message: "interrupted again")

    expect(provider).to have_received(:emit_event).once
    expect(provider).to have_received(:emit_event)
      .with(OpenFeature::SDK::ProviderEvent::PROVIDER_STALE, hash_including(:message))
  end

  it "shutdown unsubscribes the listeners and closes the client" do
    status_provider = double(remove_listener: nil)
    flag_tracker = double(remove_listener: nil)
    allow(provider.client).to receive_messages(close: nil, data_source_status_provider: status_provider, flag_tracker: flag_tracker)

    provider.shutdown

    expect(status_provider).to have_received(:remove_listener).with(instance_of(LaunchDarkly::OpenFeature::Impl::DataSourceStatusListener))
    expect(flag_tracker).to have_received(:remove_listener).with(instance_of(LaunchDarkly::OpenFeature::Impl::FlagChangeListener))
    expect(provider.client).to have_received(:close)
  end

  it "reports itself as the wrapper to LaunchDarkly" do
    client = instance_double(
      LaunchDarkly::LDClient,
      data_source_status_provider: double(add_listener: nil),
      flag_tracker: double(add_listener: nil)
    )
    allow(LaunchDarkly::LDClient).to receive(:new).and_return(client)

    described_class.new("example-key", config)

    expect(LaunchDarkly::LDClient).to have_received(:new).with(
      "example-key",
      having_attributes(wrapper_name: "open-feature-ruby-server", wrapper_version: LaunchDarkly::OpenFeature::VERSION),
      5
    )
    expect(config.wrapper_name).to be_nil
  end

  it "not providing context returns error" do
    resolution_details = provider.fetch_boolean_value(flag_key: "flag-key", default_value: true)

    expect(resolution_details.value).to be(true)
    expect(resolution_details.reason).to eq(OpenFeature::SDK::Provider::Reason::ERROR)
    expect(resolution_details.variant).to be_nil
    expect(resolution_details.error_code).to eq(OpenFeature::SDK::Provider::ErrorCode::TARGETING_KEY_MISSING)
  end

  it "evaluation results are converted to details" do
    resolution_details = provider.fetch_boolean_value(flag_key: "fallthrough-boolean", default_value: true, evaluation_context: evaluation_context)

    expect(resolution_details.value).to be(true)
    expect(resolution_details.reason).to eq("FALLTHROUGH")
    expect(resolution_details.variant).to eq("0")
    expect(resolution_details.error_code).to be_nil
  end

  it "evaluation error results are converted correctly" do
    detail = LaunchDarkly::EvaluationDetail.new(true, nil, LaunchDarkly::EvaluationReason.error(LaunchDarkly::EvaluationReason::ERROR_FLAG_NOT_FOUND))
    allow(LaunchDarkly::LDClient).to receive(:variation_detail).and_return(detail)
    resolution_details = provider.fetch_boolean_value(flag_key: "flag-key", default_value: true, evaluation_context: evaluation_context)

    expect(resolution_details.value).to be(true)
    expect(resolution_details.reason).to eq(OpenFeature::SDK::Provider::Reason::ERROR)
    expect(resolution_details.variant).to be_nil
    expect(resolution_details.error_code).to eq(OpenFeature::SDK::Provider::ErrorCode::FLAG_NOT_FOUND)
  end

  it "invalid types generate type mismatch results" do
    resolution_details = provider.fetch_string_value(flag_key: "fallthrough-boolean", default_value: "default-value", evaluation_context: evaluation_context)

    expect(resolution_details.value).to eq("default-value")
    expect(resolution_details.reason).to eq(OpenFeature::SDK::Provider::Reason::ERROR)
    expect(resolution_details.variant).to be_nil
    expect(resolution_details.error_code).to eq(OpenFeature::SDK::Provider::ErrorCode::TYPE_MISMATCH)
  end

  [
    [true, false, false, :fetch_boolean_value],
    [false, true, true, :fetch_boolean_value],
    [false, 1, false, :fetch_boolean_value],
    [false, "True", false, :fetch_boolean_value],
    [true, [], true, :fetch_boolean_value],

    ['default-string', 'return-string', 'return-string', :fetch_string_value],
    ['default-string', 1, 'default-string', :fetch_string_value],
    ['default-string', true, 'default-string', :fetch_string_value],

    [1, 2, 2, :fetch_integer_value],
    [1, 2.0, 2, :fetch_integer_value],
    [1, true, 1, :fetch_integer_value],
    [1, false, 1, :fetch_integer_value],
    [1, "", 1, :fetch_integer_value],

    [1.0, 2.0, 2.0, :fetch_float_value],
    [1.0, 2, 2.0, :fetch_float_value],
    [1.0, true, 1.0, :fetch_float_value],
    [1.0, 'return-string', 1.0, :fetch_float_value],

    [['default-value'], ['return-string'], ['return-string'], :fetch_object_value],
    [['default-value'], true, ['default-value'], :fetch_object_value],
    [['default-value'], 1, ['default-value'], :fetch_object_value],
    [['default-value'], 'return-string', ['default-value'], :fetch_object_value],
  ].each do |default_value, return_value, expected_value, method_name|
      it "check method and result match type" do
        td.update(td.flag("check-method-flag").variations(return_value).variation_for_all(0))

        method = provider.method(method_name)
        resolution_details = method.call(flag_key: "check-method-flag", default_value: default_value, evaluation_context: evaluation_context)

        expect(resolution_details.value).to eq(expected_value)
      end
  end
end
