require 'rails_helper'

RSpec.describe Captain::Assistant::AgentRunnerService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let!(:human_reply) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'Hi there')
  end
  let!(:customer_message) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'How do refunds work?')
  end

  let(:exporter) { OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new }
  let(:spans) { exporter.finished_spans }
  let(:root_span) { spans.find { |span| span.name == 'llm.captain_v2' } }
  let(:generation_spans) { spans.select { |span| span.name == 'llm.captain_v2.generation' } }
  let(:provider_requests) { [] }

  before do
    tracer_provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    tracer_provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    allow(RubyLLM.config).to receive_messages(openai_api_key: 'test-key', openai_api_base: nil)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(
      instance_double(Captain::Llm::EmbeddingService, get_embedding: Array.new(1536, 0.1))
    )
    allow(ChatwootApp).to receive(:otel_enabled?).and_return(true)
    allow(OpentelemetryConfig).to receive(:tracer).and_return(tracer_provider.tracer('test'))
  end

  def tool_call_output(name, arguments)
    { type: 'function_call', id: 'fc_1', call_id: 'call_1', name: name, arguments: arguments.to_json, status: 'completed' }
  end

  def reply_output(text)
    reply = { reasoning: 'From the FAQ', handoff: false, response_parts: [{ text: text, citation_indexes: [] }] }
    { type: 'message', id: 'msg_1', role: 'assistant', status: 'completed', content: [{ type: 'output_text', text: reply.to_json, annotations: [] }] }
  end

  def stub_provider(*outputs)
    responses = outputs.map do |output|
      {
        status: 200,
        headers: { 'Content-Type' => 'application/json' },
        body: { id: 'resp_1', object: 'response', status: 'completed', model: 'test', output: [output],
                usage: { input_tokens: 10, output_tokens: 5 } }.to_json
      }
    end
    stub_request(:post, 'https://api.openai.com/v1/responses')
      .with { |request| provider_requests << JSON.parse(request.body) }
      .to_return(*responses)
  end

  def respond
    Captain::Conversation::ResponseBuilderJob.perform_now(conversation, assistant, customer_message.id)
  end

  context 'when Captain searches the FAQs and replies' do
    let!(:faq) { create(:captain_assistant_response, assistant: assistant, embedding: Array.new(1536, 0.1), status: 'approved') }

    before do
      stub_provider(tool_call_output('captain--tools--faq_lookup', query: 'refunds'), reply_output('Refunds take five days.'))
      respond
    end

    it 'puts the history manifest on the root span only, in the order of the trace input' do
      manifest = JSON.parse(root_span.attributes['langfuse.trace.metadata.history_messages'])

      expect(manifest).to eq(
        [
          { 'id' => human_reply.id, 'sender_type' => 'human', 'created_at' => human_reply.reload.created_at.as_json },
          { 'id' => customer_message.id, 'sender_type' => 'customer', 'created_at' => customer_message.reload.created_at.as_json }
        ]
      )
      expect(JSON.parse(root_span.attributes['langfuse.trace.input']).pluck('content')).to eq(['Hi there', 'How do refunds work?'])

      child_spans = spans - [root_span]
      expect(child_spans.map(&:name)).to include('llm.captain_v2.generation', 'llm.captain_v2.tool.captain--tools--faq_lookup')
      expect(child_spans.flat_map { |span| span.attributes.keys }.grep(/history_messages/)).to be_empty
    end

    it 'does not send the message metadata to the model' do
      expect(provider_requests.size).to eq(2)
      expect(provider_requests.to_json).not_to match(/sender_type|created_at/)
    end

    it 'links every span to the customer message being answered' do
      expect(root_span.attributes['langfuse.trace.metadata.responding_to_message_id']).to eq(customer_message.id.to_s)
      expect(generation_spans.map { |span| span.attributes['langfuse.observation.metadata.responding_to_message_id'] })
        .to eq([customer_message.id.to_s] * 2)
    end

    it 'records the FAQs found and their distances on the tool span' do
      tool_span = spans.find { |span| span.name == 'llm.captain_v2.tool.captain--tools--faq_lookup' }

      expect(JSON.parse(tool_span.attributes['langfuse.observation.metadata.faq_results'])).to contain_exactly(
        include('id' => faq.id, 'distance' => be_within(0.0001).of(0), 'documentable_type' => faq.documentable_type,
                'documentable_id' => faq.documentable_id)
      )
    end

    it 'records the offered tools on each generation and their definitions once' do
      first, second = generation_spans.map(&:attributes)
      sent_tools = provider_requests.first['tools']

      expect(JSON.parse(first['langfuse.observation.metadata.available_tools'])).to match_array(sent_tools.pluck('name'))
      expect(second['langfuse.observation.metadata.available_tools']).to eq(first['langfuse.observation.metadata.available_tools'])

      definition = JSON.parse(first['langfuse.observation.metadata.tool_definitions']).find { |tool| tool['name'] == 'captain--tools--faq_lookup' }
      expect(definition['description']).to eq(Captain::Tools::FaqLookupTool.description)
      expect(definition.dig('parameters', 'properties')).to have_key('query')
      expect(JSON.parse(first['langfuse.observation.metadata.response_schema']).dig('schema', 'properties')).to have_key('response_parts')
      expect(second.keys).not_to include('langfuse.observation.metadata.tool_definitions', 'langfuse.observation.metadata.response_schema')
    end

    it 'saves the trace id on the agent session' do
      expect(Captain::AgentSession.last.trace_id).to eq(root_span.hex_trace_id)
    end
  end

  context 'when Captain has custom, MCP and handoff tools' do
    let!(:scenario) { create(:captain_scenario, assistant: assistant, account: account) }
    let!(:custom_tool) { create(:captain_custom_tool, :with_bearer_auth, account: account, assistant: assistant) }
    let!(:mcp_tool) do
      server = Captain::McpServer.create!(account: account, assistant: assistant, name: 'Invoicely', url: 'https://mcp.example.com/mcp')
      schema = { 'type' => 'object', 'properties' => { 'status' => { 'type' => 'string' } }, 'required' => [] }
      definition = { 'name' => 'list_invoices', 'description' => 'List invoices', 'input_schema' => schema, 'read_only' => true }
      server.sync_tools({ 'list_invoices' => {} }, { 'list_invoices' => definition })
      server.tools.first
    end

    before do
      account.enable_features!('captain_mcp_servers')
      stub_provider(tool_call_output("handoff_to_#{scenario.agent.name}", {}), reply_output('Refunds take five days.'))
      respond
    end

    it 'records the definitions the model received for each agent' do
      tool_definitions = generation_spans.map { |span| JSON.parse(span.attributes['langfuse.observation.metadata.tool_definitions']) }
      recorded = tool_definitions.map { |tools| tools.map { |tool| tool.slice('name', 'description') } }
      sent = provider_requests.map { |request| request['tools'].map { |tool| tool.slice('name', 'description') } }

      expect(recorded).to eq(sent)
      expect(recorded.first.pluck('name')).to include("handoff_to_#{scenario.agent.name}", custom_tool.slug, mcp_tool.captain_name)
      expect(tool_definitions.first.find { |tool| tool['name'] == mcp_tool.captain_name }.dig('parameters', 'properties')).to have_key('status')
    end

    it 'leaves custom tool credentials out of the trace' do
      expect(spans.flat_map { |span| span.attributes.values }.join).not_to include('test_bearer_token_123')
    end
  end

  it 'records no history manifest when the messages are not stored, as in the playground' do
    stub_provider(reply_output('Refunds take five days.'))

    described_class.new(assistant: assistant, run_options: described_class::RunOptions.new(source: 'playground'))
                   .generate_response(message_history: [{ role: 'user', content: 'How do refunds work?' }])

    expect(root_span.attributes).not_to have_key('langfuse.trace.metadata.history_messages')
  end

  it 'links the rewrite trace to the same message and keeps the trace id of the main run' do
    allow(Captain::MessageLengthLimit).to receive(:for).and_return(30)
    stub_provider(reply_output('Refunds take five days to reach your bank account.'), reply_output('Refunds take five days.'))

    respond

    rewrite_span = spans.find { |span| span.name == 'llm.captain_v2.rewrite' }
    expect(rewrite_span.attributes['langfuse.trace.metadata.responding_to_message_id']).to eq(customer_message.id.to_s)
    expect(rewrite_span.attributes).not_to have_key('langfuse.trace.metadata.history_messages')
    expect(Captain::AgentSession.last.trace_id).to eq(root_span.hex_trace_id)
  end

  it 'saves no trace id when tracing is disabled' do
    allow(ChatwootApp).to receive(:otel_enabled?).and_return(false)
    stub_provider(tool_call_output('captain--tools--faq_lookup', query: 'refunds'), reply_output('Refunds take five days.'))

    respond

    expect(spans).to be_empty
    expect(Captain::AgentSession.last.trace_id).to be_nil
  end

  it 'saves no trace id when tracing is enabled without a working exporter' do
    allow(OpentelemetryConfig).to receive(:tracer).and_return(OpenTelemetry::Trace::Tracer.new)
    stub_provider(reply_output('Refunds take five days.'))

    respond

    expect(Captain::AgentSession.last.trace_id).to be_nil
  end
end
