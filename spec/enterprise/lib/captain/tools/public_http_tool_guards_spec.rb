require 'rails_helper'

RSpec.describe Captain::Tools::PublicHttpTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: create(:contact, account: account)) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox, contact: contact_inbox.contact) }
  let(:tool_context) { Struct.new(:state).new({ account_id: account.id, conversation: { id: conversation.id } }) }
  let(:installation_id) { SecureRandom.uuid }
  let(:source_metadata) do
    { 'source' => 'github', 'repository' => 'chatwoot/tools', 'path' => 'payments', 'tool_id' => 'refund_payment', 'revision' => 'a' * 40,
      'version' => '1.0.0', 'manifest_digest' => "sha256:#{'b' * 64}", 'installation_id' => installation_id }
  end
  let(:guards) do
    {
      'idempotency_header' => 'Idempotency-Key',
      'settings' => %w[max_age_days max_amount max_refunds],
      'lookups' => {
        'payment' => { 'url' => 'https://example.com/payments/{{ payment | url_encode }}' },
        'history' => { 'for_each' => 'customer_id', 'url' => 'https://example.com/charges?customer={{ item | url_encode }}' }
      },
      'rules' => [
        { 'check' => 'within_days', 'value' => 'payment.created', 'limit' => 'max_age_days', 'reason' => 'The payment is too old.' },
        { 'check' => 'at_most', 'value' => 'payment.amount', 'limit' => 'max_amount', 'reason' => 'The amount is above the limit.' },
        { 'check' => 'under', 'value' => 'length(history[].data[] | [?refunded])', 'limit' => 'max_refunds',
          'reason' => 'The customer had too many refunds.' }
      ]
    }
  end
  let(:limits) { { 'max_age_days' => 30, 'max_amount' => 5000, 'max_refunds' => 2 } }
  let(:refund_tool) do
    create(:captain_custom_tool, account: account, assistant: assistant, source_metadata: source_metadata, http_method: 'POST',
                                 endpoint_url: 'https://example.com/refunds?payment={{ payment | url_encode }}',
                                 param_schema: [{ 'name' => 'payment', 'type' => 'string', 'description' => 'Payment',
                                                  'source' => 'stored.payment_id' }],
                                 response_template: 'Refunded {{ r.id }} for {{ r.amount }}', guards: guards, settings: limits)
  end
  let(:payment) { { id: 'pi_jane', amount: 2900, created: 2.days.ago.to_i } }
  let(:charges) { [{ refunded: false }] }
  let(:refund_stub) do
    stub_request(:post, 'https://example.com/refunds?payment=pi_jane').to_return(status: 200, body: { id: 're_1', amount: 2900 }.to_json)
  end

  def refund(**params)
    described_class.new(assistant, refund_tool).perform(tool_context, **params)
  end

  before do
    verification = instance_double(Captain::EmailVerification, verified_email: 'jane@example.com', verified_ttl: 1.hour)
    allow(Captain::EmailVerification).to receive(:new).with(conversation).and_return(verification)
    store = Captain::ToolStore.new(conversation, installation_id, 'jane@example.com')
    store.write('payment_id', ['pi_jane'])
    store.write('customer_id', %w[cus_a cus_b])
    stub_request(:get, 'https://example.com/payments/pi_jane').to_return(status: 200, body: payment.to_json)
    stub_request(:get, %r{\Ahttps://example.com/charges}).to_return(status: 200, body: { data: charges }.to_json)
    refund_stub
  end

  it 'sends the request when every rule passes and returns what the provider did' do
    expect(refund).to eq('Refunded re_1 for 2900')
    expect(WebMock).to have_requested(:get, 'https://example.com/charges?customer=cus_a')
    expect(WebMock).to have_requested(:get, 'https://example.com/charges?customer=cus_b')
    expect(refund_stub).to have_been_requested.once
  end

  it 'sends an idempotency key that differs for another conversation' do
    keys = []
    refund_stub.with { |request| keys << request.headers['Idempotency-Key'] }

    refund
    other_conversation = create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox, contact: contact_inbox.contact)
    allow(Captain::EmailVerification).to receive(:new).with(other_conversation)
                                                      .and_return(instance_double(Captain::EmailVerification, verified_email: 'jane@example.com',
                                                                                                              verified_ttl: 1.hour))
    other_store = Captain::ToolStore.new(other_conversation, installation_id, 'jane@example.com')
    other_store.write('payment_id', ['pi_jane'])
    other_store.write('customer_id', ['cus_a'])
    other_context = Struct.new(:state).new({ account_id: account.id, conversation: { id: other_conversation.id } })
    described_class.new(assistant, refund_tool).perform(other_context)

    expect(keys.size).to eq(2)
    expect(keys.first).to match(/\A\h{64}\z/)
    expect(keys.second).not_to eq(keys.first)
  end

  it 'leaves a private note for agents when the request succeeds' do
    refund

    note = conversation.messages.where(private: true).last
    expect(note.content).to include(refund_tool.title, 'Refunded re_1 for 2900')
    expect(note.sender).to eq(assistant)
  end

  it 'shortens a long result in the note for agents and still returns the result' do
    stub_request(:post, 'https://example.com/refunds?payment=pi_jane').to_return(status: 200, body: { id: 're_1', amount: 'x' * 200_000 }.to_json)

    result = refund

    expect(result).to start_with('Refunded re_1 for xxx')
    expect(conversation.messages.where(private: true).last.content.length).to be < 21_000
  end

  describe 'a repeated call' do
    def request_key
      Captain::ToolGuards.new(refund_tool, conversation: conversation, arguments: { payment: 'pi_jane' }, store: nil, fetch: nil).request_key
    end

    it 'returns the first result after the first call finished, without checking the rules or sending again' do
      first = refund
      # The first refund now counts against the limit, so checking the rules again would refuse
      stub_request(:get, %r{\Ahttps://example.com/charges}).to_return(status: 200, body: { data: [{ refunded: true }] }.to_json)

      expect(refund).to eq(first)
      expect(refund_stub).to have_been_requested.once
      expect(WebMock).to have_requested(:get, 'https://example.com/payments/pi_jane').once
      expect(conversation.messages.where(private: true).count).to eq(1)
    end

    it 'says the result is not known while the first call may still be running' do
      Captain::ToolRequestMarker.new(request_key).take

      result = refund

      expect(result).to include('already sent', 'Do not tell the customer it was done', 'hand the conversation to a support agent')
      expect(result).not_to include('nothing changed')
      expect(WebMock).not_to have_requested(:any, %r{\Ahttps://example.com})
    end

    it 'checks the rules again after a refusal, because nothing was sent' do
      refund_tool.update!(settings: limits.merge('max_amount' => nil))
      expect(refund).to include('Not done: This action is turned off')

      refund_tool.update!(settings: limits)
      expect(refund).to eq('Refunded re_1 for 2900')
      expect(refund_stub).to have_been_requested.once
    end
  end

  it 'refuses a payment that was not found for the verified customer, before any request' do
    expect(refund(payment: 'pi_someone_else')).to include('payment must be one of: pi_jane')
    expect(WebMock).not_to have_requested(:get, %r{\Ahttps://example.com/payments})
    expect(refund_stub).not_to have_been_requested
  end

  shared_examples 'a refused refund' do |reason|
    it "does not send the request and tells the model nothing changed: #{reason}" do
      result = refund

      expect(result).to include("Not done: #{reason}", 'The request was not sent, so nothing changed',
                                'Do not tell the customer it was done', 'hand the conversation to a support agent')
      expect(refund_stub).not_to have_been_requested
    end
  end

  context 'when the payment is older than the limit' do
    let(:payment) { { id: 'pi_jane', amount: 2900, created: 31.days.ago.to_i } }

    it_behaves_like 'a refused refund', 'The payment is too old.'
  end

  context 'when the amount is above the limit' do
    let(:payment) { { id: 'pi_jane', amount: 5001, created: 2.days.ago.to_i } }

    it_behaves_like 'a refused refund', 'The amount is above the limit.'
  end

  context 'when the refunds across all records of the customer reach the limit' do
    # One refund on each of the two stored customers
    let(:charges) { [{ refunded: true }, { refunded: false }] }

    it_behaves_like 'a refused refund', 'The customer had too many refunds.'
  end

  context 'when the limits are not set' do
    let(:limits) { { 'max_age_days' => 30, 'max_amount' => nil } }

    it_behaves_like 'a refused refund', 'This action is turned off for this assistant.'

    it 'does not look anything up' do
      refund

      expect(WebMock).not_to have_requested(:get, %r{\Ahttps://example.com})
    end
  end

  context 'when a lookup fails' do
    before { stub_request(:get, 'https://example.com/payments/pi_jane').to_return(status: 500) }

    it_behaves_like 'a refused refund', 'The rules for this action could not be checked.'
  end

  context 'when a looked up value is missing' do
    let(:payment) { { id: 'pi_jane', created: 2.days.ago.to_i } }

    it_behaves_like 'a refused refund', 'The rules for this action could not be checked.'
  end

  it 'does not read a provider error as success or as nothing changed' do
    stub_request(:post, 'https://example.com/refunds?payment=pi_jane').to_return(status: 402, body: '{"error": {"message": "declined"}}')

    result = refund

    expect(result).to include('It is not known whether this request was done', 'Do not tell the customer it was done')
    expect(result).not_to include('Refunded', 'nothing changed')
  end

  it 'does not say the request failed when reading the response fails after the provider acted' do
    allow(refund_tool).to receive(:format_response).and_raise(Liquid::Error)

    expect(refund).to include('It is not known whether this request was done')
    expect(refund_stub).to have_been_requested.once
  end

  it 'is refused where an admin or an agent is the user' do
    result = refund_tool.tool(assistant, base_class: Captain::Tools::CopilotHttpTool).perform(tool_context, payment: 'pi_jane')

    expect(result).to include('runs only in a conversation with a customer')
    expect(WebMock).not_to have_requested(:any, %r{\Ahttps://example.com})
  end
end
