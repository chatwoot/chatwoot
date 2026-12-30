require 'rails_helper'

RSpec.describe ConversationMonitors::DecisionService do
  subject(:evaluate) { client.evaluate(state: state, monitors: [monitor]) }

  let(:account) { create(:account) }
  let(:monitor) { create(:conversation_monitor, account: account) }
  let(:client) { described_class.new(account_id: account.id) }
  let(:state) { { messages: [{ speaker: 'customer', text: 'Please refund this charge.' }], truncated: false } }
  let!(:api_key) do
    InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPENROUTER_API_KEY').tap do |config|
      config.update!(value: 'openrouter-test-key')
    end
  end
  let(:endpoint) { "#{ConversationMonitors::Configuration::ENDPOINT}/v1/systemone" }
  let(:response_body) do
    { id: 'gen-test', model: 'typesafe/jev-1.14-20261014', provider: 'TypeSafe',
      answers: { monitor.id.to_s => { type: 'noul', noul: 0.9 } }, usage: { input_tokens: 100, output_tokens: 10, cost: 0.00003 } }
  end

  before do
    stub_request(:post, endpoint).with(headers: { 'Authorization' => 'Bearer openrouter-test-key' })
                                 .to_return(status: 200, body: response_body.to_json)
  end

  after { GlobalConfig.clear_cache }

  it 'counts a successful provider call without Redis token accounting' do
    allow(Redis::Alfred).to receive(:with).and_raise(Redis::CannotConnectError, 'test outage')

    expect(evaluate).to eq(response_body.deep_stringify_keys)
    expect(ConversationMonitors::Usage.new(account.id).snapshot[:used]).to eq(1)
    expect(WebMock).to have_requested(:post, endpoint).once
  end

  it 'does not charge the account or call the provider when credit persistence fails' do
    allow(ConversationMonitors::DailyUsage).to receive(:record_call!).and_raise(ActiveRecord::StatementInvalid)

    expect { evaluate }.to(raise_error { |error| expect(error.class.name).to eq('ActiveRecord::StatementInvalid') })
    expect(ConversationMonitors::Usage.new(account.id).snapshot[:used]).to eq(0)
    expect(WebMock).not_to have_requested(:post, endpoint)
  end

  it 'keeps the charge for an attempted provider call that times out' do
    stub_request(:post, endpoint).to_timeout

    expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError, 'provider_unavailable')
    expect(ConversationMonitors::Usage.new(account.id).snapshot[:used]).to eq(1)
    expect(WebMock).to have_requested(:post, endpoint).once
  end

  { 401 => 'credentials_invalid', 429 => 'provider_busy' }.each do |status, code|
    it "retains the call credit after a #{status} rejection" do
      stub_request(:post, endpoint).to_return(status: status)

      expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError, code)
      expect(ConversationMonitors::Usage.new(account.id).snapshot[:used]).to eq(1)
    end
  end

  it 'uses the shared installation credential and the OpenRouter System One contract' do
    result = evaluate

    expect(WebMock).to have_requested(:post, endpoint).with { |request|
      body = JSON.parse(request.body)
      body['model'] == 'typesafe/jev-1.14' && body['state'] == state.as_json &&
        body['questions'][monitor.id.to_s]['type'] == 'noul' &&
        body['questions'][monitor.id.to_s].dig('instructions', 'condition') == monitor.condition
    }.once
    expect(result).to include('model' => 'typesafe/jev-1.14-20261014', 'provider' => 'TypeSafe')
    expect(described_class.score(result['answers'][monitor.id.to_s])).to eq(0.9)
    expect(ConversationMonitors::Usage.new(account.id).snapshot[:used]).to eq(1)
    expect(ConversationMonitors::Configuration.model).to eq('typesafe/jev-1.14')
  end

  it 'records the provider call as a Jev generation when Langfuse is enabled' do
    span = instance_double(OpenTelemetry::Trace::Span, set_attribute: nil)
    tracer = instance_double(OpenTelemetry::Trace::Tracer)
    allow(ChatwootApp).to receive(:otel_enabled?).and_return(true)
    allow(OpentelemetryConfig).to receive(:tracer).and_return(tracer)
    allow(tracer).to receive(:in_span).and_yield(span)
    stub_const('ConversationMonitors::Configuration::TRACE_SAMPLE_PERCENT', 100)

    result = client.evaluate(state: state, monitors: [monitor])

    expect(result).to eq(response_body.deep_stringify_keys)
    expect(tracer).to have_received(:in_span).with('llm.jev.conversation_monitors', kind: :client)
    expect(span).to have_received(:set_attribute).with('langfuse.observation.input', a_string_including('"model":"typesafe/jev-1.14"'))
    expect(span).to have_received(:set_attribute).with('gen_ai.usage.input_tokens', 100)
    expect(WebMock).to have_requested(:post, endpoint).once
  end

  %w[jev-1.13.0 typesafe/jev-1.13].each do |model|
    it "upgrades existing #{model} monitors without changing their stored definition" do
      legacy_monitor = create(:conversation_monitor, account: account, model: model)

      client.evaluate(state: state, monitors: [legacy_monitor])

      expect(WebMock).to have_requested(:post, endpoint).with { |request| JSON.parse(request.body)['model'] == 'typesafe/jev-1.14' }.once
      expect(legacy_monitor.reload.model).to eq(model)
    end
  end

  it 'reads changed credentials and endpoint from installation settings for subsequent calls' do
    evaluate
    custom_endpoint = 'https://openrouter.ai/api/alpha'
    api_key.update!(value: 'rotated-test-key')
    InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT').update!(value: custom_endpoint)
    custom_request = stub_request(:post, "#{custom_endpoint}/v1/systemone")
                     .with(headers: { 'Authorization' => 'Bearer rotated-test-key' })
                     .to_return(status: 200, body: response_body.to_json)

    client.evaluate(state: state, monitors: [monitor])

    expect(custom_request).to have_been_requested.once
    expect(WebMock).to have_requested(:post, endpoint).once
  end

  it 'does not use the old TypeSafe credential or consume credits when OpenRouter is not configured' do
    api_key.destroy!

    with_modified_env(TYPESAFE_API_KEY: 'old-typesafe-key') do
      expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError, 'not_configured')
    end

    expect(WebMock).not_to have_requested(:post, endpoint)
    expect(ConversationMonitors::DailyUsage.where(account: account)).not_to exist
  end

  it 'keeps provider credit exhaustion distinct from the account monthly allowance' do
    stub_request(:post, endpoint).to_return(status: 402)

    expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError) { |error|
      expect(error.code).to eq('provider_credits_exhausted')
      expect(error).not_to be_retryable
    }
    expect(ConversationMonitors::Usage.new(account.id).snapshot).to include(used: 1, limit_reached: false)
  end

  [400, 404, 422].each do |status|
    it "does not repeatedly retry a rejected model or request (#{status})" do
      stub_request(:post, endpoint).to_return(status: status)

      expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError) { |error|
        expect(error.code).to eq('invalid_request')
        expect(error).not_to be_retryable
      }
    end
  end

  it 'rejects malformed provider usage instead of accepting the classification' do
    stub_request(:post, endpoint).to_return(status: 200, body: response_body.merge(usage: { cost: 0.01 }).to_json)

    expect { evaluate }.to raise_error(CustomExceptions::MonitorEvaluationError, 'invalid_response')
  end
end
