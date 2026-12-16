require 'rails_helper'

RSpec.describe Captain::Tools::StripeRefundPaymentTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:tool) { described_class.new(assistant) }
  let(:tool_context) { Struct.new(:state).new({ conversation: { id: conversation.id } }) }
  let(:limits) { { 'max_amounts' => { 'usd' => 5000 }, 'max_payment_age_days' => 30, 'max_refunds' => 2, 'refund_period_days' => 30 } }
  let(:verified_email) { 'jane@example.com' }
  let(:charge_attributes) { {} }
  let(:charge) do
    Stripe::Charge.construct_from({ id: 'ch_owned', customer: 'cus_jane', amount: 2900, amount_refunded: 0, currency: 'usd', status: 'succeeded',
                                    paid: true, refunded: false, disputed: false, created: 2.days.ago.to_i,
                                    refunds: { data: [], has_more: false } }.merge(charge_attributes))
  end
  let(:refund) { Stripe::Refund.construct_from(id: 're_1', amount: 2900, currency: 'usd', charge: 'ch_owned', status: 'succeeded') }
  let(:customer_charges) { [charge] }
  let!(:hook) do
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.hour.from_now.to_i }.to_json,
                               settings: { 'captain' => { 'enabled' => true, 'refund_limits' => limits } })
  end

  def stripe_list(records)
    list = Stripe::ListObject.construct_from(data: records, has_more: false)
    allow(list).to receive(:auto_paging_each) { |&block| records.each(&block) }
    list
  end

  before do
    account.enable_features!('captain_stripe')
    allow(Integrations::Stripe::Oauth).to receive(:livemode?).and_return(false)
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return(verified_email)
    customer = Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com')
    allow(Stripe::Customer).to receive_messages(list: stripe_list([customer]), search: stripe_list([]))
    allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything).and_return(charge)
    allow(Stripe::Charge).to receive(:list) { stripe_list(customer_charges) }
    allow(Stripe::Refund).to receive(:create).and_return(refund)
  end

  after do
    hook.reauthorized!
    Redis::Alfred.scan_each(match: 'CAPTAIN::STRIPE::*') { |key| Redis::Alfred.delete(key) }
  end

  def refund_payment(payment_id = 'ch_owned')
    tool.perform(tool_context, payment_id: payment_id)
  end

  it 'refunds the remaining amount once, with an idempotency key, and leaves a private note' do
    result = refund_payment

    expect(result).to include('Refunded 29.00 USD for payment ch_owned', 're_1')
    expect(Stripe::Refund).to have_received(:create).once.with(
      hash_including(charge: 'ch_owned', amount: 2900), hash_including(api_key: 'token', idempotency_key: match(/\A\h{64}\z/))
    )
    note = conversation.messages.last
    expect(note).to have_attributes(private: true, sender: assistant)
    expect(note.content).to include('29.00 USD', 'ch_owned', 're_1')
  end

  it 'returns the saved result for a repeated call without sending a second refund' do
    first = refund_payment

    expect(refund_payment).to eq(first)
    expect(Stripe::Refund).to have_received(:create).once
  end

  it 'says the result is unknown while an earlier call for the same payment may still be running' do
    Captain::Stripe::RequestMarker.new(conversation_id: conversation.id, action: 'refund', object_id: 'ch_owned').take

    expect(refund_payment).to eq(described_class::REQUEST_PENDING)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'keeps the marker when the request was sent and Stripe did not answer' do
    allow(Stripe::Refund).to receive(:create).and_raise(Stripe::APIConnectionError.new('timeout'))

    expect(refund_payment).to eq(described_class::REQUEST_PENDING)
    expect(refund_payment).to eq(described_class::REQUEST_PENDING)
    expect(Stripe::Refund).to have_received(:create).once
  end

  it 'refuses a customer who has not verified an email' do
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return(nil)

    expect(refund_payment).to eq(Captain::ParamSources::UNVERIFIED)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'refuses a payment that belongs to another Stripe customer' do
    allow(Stripe::Charge).to receive(:retrieve).with('ch_other', anything)
                                               .and_return(Stripe::Charge.construct_from(charge.to_hash.merge(id: 'ch_other', customer: 'cus_other')))

    expect(refund_payment('ch_other')).to eq(Captain::Stripe::Billing::NOT_OWNED)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'refuses an ID that is not a payment ID, without asking Stripe' do
    expect(refund_payment('pi_123/../refunds')).to eq(Captain::Stripe::Billing::NOT_OWNED)
    expect(Stripe::Charge).not_to have_received(:retrieve)
  end

  it 'keeps only Stripe customers whose email is the verified one' do
    allow(Stripe::Customer).to receive(:list).and_return(stripe_list([Stripe::Customer.construct_from(id: 'cus_jane', email: 'other@example.com')]))

    expect(refund_payment).to eq(Captain::Tools::StripeBaseTool::NO_CUSTOMER)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  context 'when the admin has not saved refund limits' do
    let(:limits) { nil }

    it 'makes no refund' do
      expect(refund_payment).to eq(described_class::REFUNDS_OFF)
      expect(Stripe::Refund).not_to have_received(:create)
    end
  end

  context 'when the assistant has its own access' do
    def apply_access(entry)
      hook.update!(settings: hook.settings.deep_merge('captain' => { 'assistants' => { assistant.id.to_s => entry } }))
    end

    it 'applies the limits of the assistant instead of the account defaults' do
      apply_access('access' => 'custom', 'refund_limits' => limits.merge('max_amounts' => { 'usd' => 2000 }))

      expect(refund_payment).to include(Captain::Stripe::RefundRules::REASONS.fetch(:amount), 'was not sent to Stripe')
      expect(Stripe::Refund).not_to have_received(:create)

      apply_access('access' => 'custom', 'refund_limits' => limits.merge('max_amounts' => { 'usd' => 3000 }))
      expect(refund_payment).to include('Refunded 29.00 USD')
    end

    it 'counts refunds made through any assistant against its own maximum' do
      earlier_refund = { id: 're_earlier', status: 'succeeded', created: 1.day.ago.to_i }
      earlier = Stripe::Charge.construct_from(id: 'ch_earlier', amount_refunded: 100, created: 5.days.ago.to_i,
                                              refunds: { data: [earlier_refund], has_more: false })
      allow(Stripe::Charge).to receive(:list).and_return(stripe_list([charge, earlier]))
      apply_access('access' => 'custom', 'refund_limits' => limits.merge('max_refunds' => 1))

      expect(refund_payment).to include(Captain::Stripe::RefundRules::REASONS.fetch(:count))
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'makes no refund for an assistant that is billing only, and none without Stripe access' do
      apply_access('access' => 'billing_only')
      expect(refund_payment).to eq(described_class::REFUNDS_OFF)

      apply_access('access' => 'none')
      expect(refund_payment).to eq(Captain::Stripe::Session::NOT_CONNECTED)
      expect(Stripe::Refund).not_to have_received(:create)
    end
  end

  shared_examples 'a refused refund' do |reason|
    it "refuses and sends nothing, and a later call checks the rules again (#{reason})" do
      expect(refund_payment).to include(Captain::Stripe::RefundRules::REASONS.fetch(reason), 'was not sent to Stripe')
      expect(refund_payment).to include(Captain::Stripe::RefundRules::REASONS.fetch(reason))
      expect(Stripe::Refund).not_to have_received(:create)
    end
  end

  context 'when the amount is above the limit for its currency' do
    let(:charge_attributes) { { amount: 5001 } }

    it_behaves_like 'a refused refund', :amount
  end

  context 'when the payment is in a currency with no limit' do
    let(:charge_attributes) { { currency: 'jpy' } }

    it_behaves_like 'a refused refund', :currency
  end

  context 'when the payment is older than the refund window' do
    let(:charge_attributes) { { created: 31.days.ago.to_i } }

    it_behaves_like 'a refused refund', :age
  end

  context 'when the payment is already refunded' do
    let(:charge_attributes) { { refunded: true, amount_refunded: 2900 } }

    it_behaves_like 'a refused refund', :already_refunded
  end

  context 'when the customer already has the allowed number of refunds in the period' do
    let(:customer_charges) do
      recent = { id: 're_a', status: 'succeeded', created: 3.days.ago.to_i }
      # Refunded last week on a payment from last year: counted by the refund date, not the payment date
      old_payment = Stripe::Charge.construct_from(id: 'ch_old', amount_refunded: 100, created: 1.year.ago.to_i,
                                                  refunds: { data: [recent, recent.merge(id: 're_b')], has_more: false })
      [charge, old_payment]
    end

    it_behaves_like 'a refused refund', :count
  end

  it 'does not count refunds made before the period or refunds that failed' do
    outside = [{ id: 're_old', status: 'succeeded', created: 40.days.ago.to_i }, { id: 're_failed', status: 'failed', created: 1.day.ago.to_i },
               { id: 're_recent', status: 'succeeded', created: 1.day.ago.to_i }]
    other = Stripe::Charge.construct_from(id: 'ch_old', amount_refunded: 100, created: 50.days.ago.to_i, refunds: { data: outside, has_more: false })
    allow(Stripe::Charge).to receive(:list).and_return(stripe_list([charge, other]))

    expect(refund_payment).to include('Refunded 29.00 USD')
  end

  it 'refuses an uncaptured charge' do
    uncaptured = Stripe::Charge.construct_from(charge.to_hash.merge(captured: false))
    allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything).and_return(uncaptured)

    expect(refund_payment).to include(Captain::Stripe::RefundRules::REASONS.fetch(:not_paid))
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'bounds total charges counted across all matching Stripe customers' do
    stub_const('Captain::Stripe::Billing::MAX_PAYMENTS', 2)
    customers = [
      Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com'),
      Stripe::Customer.construct_from(id: 'cus_jane_2', email: 'jane@example.com')
    ]
    allow(Stripe::Customer).to receive_messages(list: stripe_list(customers), search: stripe_list([]))
    extra = Stripe::Charge.construct_from(charge.to_hash.merge(id: 'ch_extra'))
    allow(Stripe::Charge).to receive(:list) { stripe_list([charge, extra]) }

    expect(refund_payment).to eq(Captain::Stripe::Billing::TOO_MANY_PAYMENTS)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'prompts reauthorization on OAuth2 invalid_grant during token refresh' do
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('STRIPE_APP_SECRET_KEY').and_return('sk_test_app')
    hook.update!(access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.minute.ago.to_i }.to_json)
    stub_request(:post, 'https://api.stripe.com/v1/oauth/token')
      .to_return(status: 400, headers: { 'Content-Type' => 'application/json' }, body: '{"error":"invalid_grant"}')

    expect(refund_payment).to eq(Captain::Tools::StripeBaseTool::UNAVAILABLE)
    expect(hook).to be_reauthorization_required
  end

  it 'prompts reauthorization and releases the marker on Stripe::AuthenticationError during refund creation' do
    allow(Stripe::Refund).to receive(:create).and_raise(Stripe::AuthenticationError.new('expired'))

    expect(refund_payment).to eq(Captain::Tools::StripeBaseTool::UNAVAILABLE)
    expect(hook).to be_reauthorization_required

    hook.reauthorized!
    allow(Stripe::Refund).to receive(:create).and_return(refund)
    expect(refund_payment).to include('Refunded 29.00 USD')
  end

  it 'still returns the refund confirmation and writes the note if finishing the marker fails' do
    marker = Captain::Stripe::RequestMarker.new(conversation_id: conversation.id, action: 'refund', object_id: 'ch_owned')
    allow(Captain::Stripe::RequestMarker).to receive(:new).and_return(marker)
    allow(marker).to receive(:finish).and_raise(Redis::CannotConnectError)

    expect(refund_payment).to include('Refunded 29.00 USD for payment ch_owned', 're_1')
    expect(conversation.messages.last.content).to include('29.00 USD', 'ch_owned', 're_1')
  end
end
