require 'rails_helper'

RSpec.describe Captain::CannedResponseSuggestionService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:endpoint) { 'https://openrouter.ai/api/v1/systemone' }
  let(:response) { { model: 'typesafe/jev-1.14-20261014', answers: {}, usage: { input_tokens: 15, output_tokens: 0 } } }
  let(:sent_body) { JSON.parse(WebMock::RequestRegistry.instance.requested_signatures.hash.keys.last.body) }
  let(:result) { described_class.new(account: account, conversation: conversation, user: agent).perform }

  before do
    allow(GlobalConfigService).to receive(:load).with('CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT', nil)
                                                .and_return('https://openrouter.ai/api')
    allow(GlobalConfigService).to receive(:load).with('CAPTAIN_OPENROUTER_API_KEY', nil).and_return('test-key')
    create(:message, conversation: conversation, account: account, message_type: :incoming, content: 'Where is my refund?')
  end

  context 'when Jev scores the canned responses' do
    let!(:refund) { create(:canned_response, account: account, short_code: 'refund', content: 'Refunds take five days.') }
    let!(:greeting) { create(:canned_response, account: account, short_code: 'greeting', content: 'Hello there.') }
    let!(:shipping) { create(:canned_response, account: account, short_code: 'shipping', content: 'We ship in two days.') }
    let(:scores) { { 'refund' => 0.9, 'greeting' => 0.2, 'shipping' => 0.6 } }

    before do
      stub_request(:post, endpoint).to_return do |request|
        questions = JSON.parse(request.body)['questions']
        scored = questions.transform_values do |question|
          { type: 'noul', noul: scores.fetch(question.dig('instructions', 'canned_response', 'short_code')) }
        end
        { status: 200, body: response.merge(answers: scored.merge('99' => { type: 'noul', noul: 1.0 })).to_json }
      end
    end

    it 'returns the responses that fit, best first, and ignores answers for responses it did not ask about' do
      expect(result).to eq([{ id: refund.id, short_code: 'refund' }, { id: shipping.id, short_code: 'shipping' }])
    end

    it 'sends the last five public messages and the start of each canned response' do
      create(:message, conversation: conversation, account: account, message_type: :outgoing, private: true, content: 'Internal note')
      create_list(:message, 5, conversation: conversation, account: account, message_type: :incoming, content: 'Any update?')
      refund.update!(content: 'a' * 500)

      result

      expect(sent_body['model']).to eq(Captain::JevClient::DEFAULT_MODEL)
      expect(sent_body.dig('state', 'conversation', 'messages')).to eq(Array.new(5) { { 'sender' => 'customer', 'text' => 'Any update?' } })
      contents = sent_body['questions'].values.map { |question| question.dig('instructions', 'canned_response', 'content') }
      expect(contents).to contain_exactly('a' * 160, greeting.content, shipping.content)
    end

    it 'records the request as a Jev generation named after the feature' do
      span = instance_double(OpenTelemetry::Trace::Span, set_attribute: nil)
      tracer = instance_double(OpenTelemetry::Trace::Tracer)
      allow(ChatwootApp).to receive(:otel_enabled?).and_return(true)
      allow(OpentelemetryConfig).to receive(:tracer).and_return(tracer)
      allow(tracer).to receive(:in_span).and_yield(span)

      expect(result.pluck(:short_code)).to eq(%w[refund shipping])
      expect(tracer).to have_received(:in_span).with('llm.jev.canned_response_suggestion', kind: :client)
      expect(span).to have_received(:set_attribute).with('langfuse.session.id', "#{account.id}_#{conversation.display_id}")
      expect(span).to have_received(:set_attribute).with('langfuse.trace.tags', ['canned_response_suggestion'].to_json)
    end

    it 'returns at most three responses' do
      extras = create_list(:canned_response, 3, account: account)
      extras.each { |canned_response| scores[canned_response.short_code] = 0.95 }

      expect(result.pluck(:short_code)).to match_array(extras.map(&:short_code))
    end

    it "leaves out another agent's personal responses" do
      other_agent = create(:user, account: account, role: :agent)
      create(:canned_response, account: account, short_code: 'private-refund', visibility: :personal, created_by: other_agent)
      mine = create(:canned_response, account: account, short_code: 'my-refund', visibility: :personal, created_by: agent)
      scores['my-refund'] = 0.99

      expect(result.first).to eq(id: mine.id, short_code: 'my-refund')
      expect(sent_body['questions'].to_json).not_to include('private-refund')
    end

    it 'returns nothing when no response fits' do
      scores.transform_values! { 0.1 }

      expect(result).to eq([])
    end
  end

  context 'when Jev cannot answer' do
    before { create(:canned_response, account: account) }

    it 'returns nothing when the request fails' do
      stub_request(:post, endpoint).to_return(status: 401, body: 'invalid key')

      expect(result).to eq([])
    end

    it 'returns nothing when the answers are malformed' do
      stub_request(:post, endpoint).to_return(status: 200, body: response.merge(answers: { '0' => 'yes' }).to_json)

      expect(result).to eq([])
    end
  end

  it 'does not call Jev when the account has no canned responses' do
    expect(result).to eq([])
    expect(WebMock).not_to have_requested(:post, endpoint)
  end

  it 'does not call Jev when the conversation has no public messages' do
    conversation.messages.destroy_all
    create(:canned_response, account: account)

    expect(result).to eq([])
    expect(WebMock).not_to have_requested(:post, endpoint)
  end
end
