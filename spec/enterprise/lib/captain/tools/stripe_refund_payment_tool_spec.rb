require 'rails_helper'

RSpec.describe Captain::Tools::StripeRefundPaymentTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  # Not the website widget, so the tool asks in text and refunds after the customer answered the confirmation. The
  # widget path is covered in refund_prompt_job_spec.
  let(:inbox) { create(:inbox, account: account, channel: build(:channel_api, account: account)) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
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
    account.enable_features!('captain_stripe', 'stripe_integration')
    allow(Integrations::Stripe::Oauth).to receive_messages(configured?: true, livemode?: false)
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

  def customer_replies(content = 'yes')
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: content)
  end

  # The confirmation in text, the customer's answer, and the call that follows a yes
  def refund_payment(payment_id = 'ch_owned')
    tool.perform(tool_context, payment_id: payment_id)
    customer_replies
    tool.perform(tool_context, payment_id: payment_id, confirmed: true)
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

    expect(refund_payment).to eq(Captain::Stripe::Refund::REQUEST_PENDING)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'keeps the marker when the request was sent and Stripe did not answer' do
    allow(Stripe::Refund).to receive(:create).and_raise(Stripe::APIConnectionError.new('timeout'))

    expect(refund_payment).to eq(Captain::Stripe::Refund::REQUEST_PENDING)
    expect(refund_payment).to eq(Captain::Stripe::Refund::REQUEST_PENDING)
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

  it 'refuses a payment ID that is not text, without raising' do
    [12, { 'id' => 'ch_owned' }, ['ch_owned']].each do |payment_id|
      expect(tool.perform(tool_context, payment_id: payment_id)).to eq(Captain::Stripe::Billing::NOT_OWNED)
    end
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'keeps only Stripe customers whose email is the verified one' do
    allow(Stripe::Customer).to receive(:list).and_return(stripe_list([Stripe::Customer.construct_from(id: 'cus_jane', email: 'other@example.com')]))

    expect(refund_payment).to eq(Captain::Tools::StripeBaseTool::NO_CUSTOMER)
    expect(Stripe::Refund).not_to have_received(:create)
  end

  context 'when the admin has not saved refund limits' do
    let(:limits) { nil }

    it 'makes no refund' do
      expect(refund_payment).to eq(Captain::Stripe::Refund::REFUNDS_OFF)
      expect(Stripe::Refund).not_to have_received(:create)
    end
  end

  context 'when the assistant has its own access' do
    def apply_access(entry)
      captain = hook.settings['captain'].merge('assistants' => { assistant.id.to_s => entry })
      hook.update!(settings: hook.settings.merge('captain' => captain))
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
      expect(refund_payment).to eq(Captain::Stripe::Refund::REFUNDS_OFF)

      apply_access('access' => 'none')
      expect(refund_payment).to eq(Captain::Stripe::Session::NOT_CONNECTED)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'rechecks the assistant policy mid-flight and refuses when the assistant is switched to billing only' do
      apply_access('access' => 'custom', 'refund_limits' => limits.merge('max_amounts' => { 'usd' => 3000 }))
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies

      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything) do
        apply_access('access' => 'billing_only')
        charge
      end

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(Captain::Stripe::Refund::STALE_AUTHORIZATION)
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

    expect(tool.perform(tool_context, payment_id: 'ch_owned')).to eq(Captain::Tools::StripeBaseTool::UNAVAILABLE)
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

  describe 'asking in text before a refund' do
    let(:other_charge) do
      Stripe::Charge.construct_from(charge.to_hash.merge(id: 'ch_other', amount: 1200, description: 'Extra seat', created: paid_at.to_i))
    end
    let(:customer_charges) { [charge, other_charge] }

    def paid_at
      2.days.ago.beginning_of_hour
    end

    def texts
      conversation.messages.where(private: false, message_type: :outgoing).order(:id).pluck(:content)
    end

    before do
      allow(Stripe::Charge).to receive(:retrieve).with('ch_other', anything).and_return(other_charge)
    end

    it 'asks the customer to confirm on the first call and refunds nothing' do
      result = tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)

      expect(result).to eq(described_class::CONFIRMATION_SHOWN)
      expect(texts.last).to include('29.00 USD', 'Reply yes to confirm')
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'refunds nothing on a second call while the customer has not answered' do
      tool.perform(tool_context, payment_id: 'ch_owned')

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::AWAITING_ANSWER)
      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::AWAITING_ANSWER)
      expect(texts.size).to eq(1)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'refunds once after the customer answered, with or without the payment ID on the second call' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies

      expect(tool.perform(tool_context, confirmed: true)).to include('Refunded 29.00 USD for payment ch_owned')
      tool.perform(tool_context, confirmed: true)
      expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_owned'), anything)
    end

    it 'does not refund after an answer when the model does not pass confirmed' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies

      expect(tool.perform(tool_context, payment_id: 'ch_owned')).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'refuses to refund when the customer declines or sends a non-affirmative reply even if the model passes confirmed' do
      ['No, please cancel', 'no', 'Yes, wait no cancel', 'maybe later'].each do |reply|
        tool.perform(tool_context, payment_id: 'ch_owned')
        customer_replies(reply)

        expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::NOT_CONFIRMED)
      end

      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'refuses to refund when the customer says yes and then immediately cancels before the tool runs' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies('yes')
      customer_replies('No, please cancel')

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::NOT_CONFIRMED)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'asks for fresh confirmation when the refundable amount or currency changes after confirmation' do
      partial_charge = Stripe::Charge.construct_from(charge.to_hash.merge(amount_refunded: 1000))
      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything).and_return(partial_charge)
      tool.perform(tool_context, payment_id: 'ch_owned')
      expect(texts.last).to include('19.00 USD')
      customer_replies('Yes!')

      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything).and_return(charge)
      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(texts.last).to include('changed to 29.00 USD')
      expect(Stripe::Refund).not_to have_received(:create)

      customer_replies('confirm')
      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to include('Refunded 29.00 USD for payment ch_owned')
      expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_owned', amount: 2900), anything)
    end

    it 'returns explicit non-success guidance for requires_action, pending, failed, and canceled Stripe refunds' do
      requires_action_refund = Stripe::Refund.construct_from(
        id: 're_action', amount: 2900, currency: 'usd', charge: 'ch_owned', status: 'requires_action',
        next_action: { type: 'display_details', display_details: { email_sent: { email_sent_to: 'jane@example.com' } } }
      )
      allow(Stripe::Refund).to receive(:create).and_return(requires_action_refund)

      result = refund_payment
      expect(result).to include(
        'requires customer action', 'status: requires_action', 'jane@example.com',
        'Do not tell the customer the money is on its way'
      )
      expect(conversation.messages.where(private: true).last.content).to include('re_action', 'Status: requires_action')

      { 'pending' => 'currently pending', 'failed' => 'did not complete', 'canceled' => 'did not complete' }.each_with_index do |(status, text), idx|
        payment_id = "ch_status#{idx}"
        status_charge = Stripe::Charge.construct_from(charge.to_hash.merge(id: payment_id))
        allow(Stripe::Charge).to receive(:retrieve).with(payment_id, anything).and_return(status_charge)
        allow(Stripe::Refund).to receive(:create).and_return(
          Stripe::Refund.construct_from(id: "re_#{status}", amount: 2900, currency: 'usd', charge: payment_id, status: status)
        )

        status_result = refund_payment(payment_id)
        expect(status_result).to include(text, "status: #{status}")
        expect(status_result).not_to include('Refunded 29.00 USD')
      end
    end

    it 'starts a new confirmation for a different payment' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies

      expect(tool.perform(tool_context, payment_id: 'ch_other', confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(texts.last).to include('12.00 USD')
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'refunds nothing when the confirmation expired' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      Redis::Alfred.delete(format(Redis::RedisKeys::CAPTAIN_STRIPE_REFUND_CONFIRMATION, conversation_id: conversation.id))
      customer_replies

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'shows a numbered list from code and resolves the number the customer chose' do
      expect(tool.perform(tool_context)).to eq(described_class::LIST_SHOWN)
      expect(texts.last.lines.map(&:strip)).to match(
        [a_string_including('2 payments'), a_string_starting_with('1. 29.00 USD'), a_string_starting_with('2. 12.00 USD'), '3. None of these']
      )

      expect(tool.perform(tool_context, choice: 3)).to eq(described_class::NONE_CHOSEN)
      expect(tool.perform(tool_context, choice: 2, confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(texts.last).to include('12.00 USD')
      customer_replies
      tool.perform(tool_context, confirmed: true)
      expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_other', amount: 1200), anything)
    end

    it 'refunds nothing when the confirmation was used up before this call could take it' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies
      # What Redis answers when the key changed or was deleted between the read and the delete
      allow(Redis::Alfred).to receive(:delete_if_equals).and_return('OK')

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'drops the confirmation when the customer then chooses none of the listed payments' do
      tool.perform(tool_context)
      customer_replies
      tool.perform(tool_context, choice: 1)
      customer_replies
      expect(tool.perform(tool_context, choice: 3)).to eq(described_class::NONE_CHOSEN)
      customer_replies

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::LIST_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'asks again when Captain replied to something else after the confirmation' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies
      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, sender: assistant,
                       content: 'Other answer')
      customer_replies

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)

      customer_replies
      expect(tool.perform(tool_context, confirmed: true)).to include('Refunded 29.00 USD')
    end

    context 'when the rules leave one payment out of two' do
      let(:customer_charges) { [charge, Stripe::Charge.construct_from(other_charge.to_hash.merge(amount: 9900))] }

      it 'lists the one payment with a line for none, and does not ask to confirm it' do
        expect(tool.perform(tool_context)).to eq(described_class::LIST_SHOWN)
        expect(texts.last.lines.map(&:strip)).to match(
          [a_string_including('1 payment I'), a_string_starting_with('1. 29.00 USD'), '2. None of these']
        )

        expect(tool.perform(tool_context, choice: 2, confirmed: true)).to eq(described_class::NONE_CHOSEN)
        expect(Stripe::Refund).not_to have_received(:create)
      end
    end

    it 'does not refund the payment of an earlier confirmation after a new list was shown' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies
      expect(tool.perform(tool_context)).to eq(described_class::LIST_SHOWN)
      customer_replies

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::LIST_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'shows the list again for a number that is not on it' do
      tool.perform(tool_context)

      expect(tool.perform(tool_context, choice: 9)).to eq(described_class::LIST_SHOWN)
      expect(tool.perform(tool_context, choice: { 'a' => 1 })).to eq(described_class::LIST_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    context 'when two payments read the same' do
      let(:charge_attributes) { { amount: 1200, description: 'Extra seat', created: paid_at.to_i + 1 } }

      it 'adds the time of day, down to the second, so the lines differ and the confirmation keeps it' do
        tool.perform(tool_context)

        first, second = texts.last.lines[1, 2].map(&:strip)
        expect(first).not_to eq(second.sub('2.', '1.'))
        expect(first).to include(Time.at(paid_at.to_i + 1).utc.strftime('at %H:%M:%S UTC'))
        tool.perform(tool_context, choice: 1)
        expect(texts.last).to include(Time.at(paid_at.to_i + 1).utc.strftime('at %H:%M:%S UTC'))
      end
    end

    it 'refuses to refund a different payment when yes replies via in_reply_to to an earlier confirmation prompt' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      first_prompt = conversation.messages.outgoing.last
      tool.perform(tool_context, payment_id: 'ch_other')

      create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                       content: 'yes', content_attributes: { in_reply_to: first_prompt.id })

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::NOT_CONFIRMED)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'does not refund when the latest confirmation prompt failed to deliver or was deleted' do
      tool.perform(tool_context, payment_id: 'ch_other')
      conversation.messages.outgoing.last.update!(status: :failed)
      customer_replies('yes')

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::LIST_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)

      tool.perform(tool_context, payment_id: 'ch_owned')
      conversation.messages.outgoing.last.update!(content_attributes: { deleted: true })
      customer_replies('yes')

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'asks for unambiguous confirmation when a bare yes follows two unanswered prompts for different payments' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      tool.perform(tool_context, payment_id: 'ch_other')
      customer_replies('yes')

      expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::CONFIRMATION_SHOWN)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    context 'when replying over an email inbox with quoted replies' do
      let(:inbox) { create(:channel_email, account: account).inbox }

      it 'accepts a quoted plain-text email reply whose extracted customer reply is yes' do
        tool.perform(tool_context, payment_id: 'ch_owned')
        raw_mail = Mail.new(
          from: 'jane@example.com',
          to: 'support@example.com',
          subject: 'Re: Refund confirmation',
          content_type: 'text/plain; charset=UTF-8',
          body: "Yes\n\nOn Thu, Dec 17, 2026 at 10:00 AM Support wrote:\n> Refund 29.00 USD? Reply yes to confirm."
        )
        presented = MailPresenter.new(raw_mail, account)
        create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                         content: presented.text_content[:full], content_attributes: { email: presented.serialized_data })

        expect(tool.perform(tool_context, confirmed: true)).to include('Refunded 29.00 USD for payment ch_owned')
        expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_owned', amount: 2900), anything)
      end

      it 'rejects an email reply where only the quoted text says yes and rejects email auto-replies' do
        tool.perform(tool_context, payment_id: 'ch_owned')
        raw_mail = Mail.new(
          from: 'jane@example.com',
          to: 'support@example.com',
          subject: 'Re: Refund confirmation',
          content_type: 'text/plain; charset=UTF-8',
          body: "\n\nOn Thu, Dec 17, 2026 at 10:00 AM Support wrote:\n> Yes"
        )
        presented = MailPresenter.new(raw_mail, account)
        create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                         content: presented.text_content[:full], content_attributes: { email: presented.serialized_data })

        expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::NOT_CONFIRMED)
        expect(Stripe::Refund).not_to have_received(:create)

        tool.perform(tool_context, payment_id: 'ch_owned')
        create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming,
                         content: 'Yes', content_attributes: { email: { auto_reply: true } })

        expect(tool.perform(tool_context, confirmed: true)).to eq(described_class::NOT_CONFIRMED)
        expect(Stripe::Refund).not_to have_received(:create)
      end
    end

    context 'when listing many charges on an SMS inbox across multiple Stripe customers' do
      let(:inbox) { create(:channel_sms, account: account).inbox }

      it 'fits the numbered payment list within the 320-character SMS limit and aligns choices with displayed rows' do
        charges_one = Array.new(5) do |idx|
          Stripe::Charge.construct_from(
            id: "ch_smsa#{idx}", customer: 'cus_jane', status: 'succeeded', paid: true, amount: 2900, amount_refunded: 0,
            currency: 'usd', refunded: false, disputed: false, created: (idx + 1).hours.ago.to_i, description: 'Monthly subscription'
          )
        end
        charges_two = Array.new(5) do |idx|
          Stripe::Charge.construct_from(
            id: "ch_smsb#{idx}", customer: 'cus_jane_2', status: 'succeeded', paid: true, amount: 1900, amount_refunded: 0,
            currency: 'usd', refunded: false, disputed: false, created: ((idx * 2) + 1).minutes.ago.to_i, description: 'Monthly subscription'
          )
        end

        allow(Stripe::Customer).to receive(:list).and_return(
          Stripe::ListObject.construct_from(
            data: [
              Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com'),
              Stripe::Customer.construct_from(id: 'cus_jane_2', email: 'jane@example.com')
            ]
          )
        )
        allow(Stripe::Charge).to receive(:list).with(hash_including(customer: 'cus_jane'), anything)
                                               .and_return(Stripe::ListObject.construct_from(data: charges_one, has_more: false))
        allow(Stripe::Charge).to receive(:list).with(hash_including(customer: 'cus_jane_2'), anything)
                                               .and_return(Stripe::ListObject.construct_from(data: charges_two, has_more: false))
        allow(Stripe::Charge).to receive(:retrieve).with('ch_smsb0', anything).and_return(charges_two.first)

        expect(tool.perform(tool_context)).to eq(described_class::LIST_SHOWN)

        posted = conversation.messages.outgoing.last
        expect(posted.outgoing_content.length).to be <= Captain::MessageLengthLimit.for(conversation)
        displayed_lines = posted.outgoing_content.lines.map(&:strip)
        none_number = displayed_lines.size - 1
        expect(displayed_lines.last).to eq("#{none_number}. None of these")
        expect(displayed_lines[1]).to include('19.00 USD')

        expect(tool.perform(tool_context, choice: 1)).to eq(described_class::CONFIRMATION_SHOWN)
        expect(texts.last).to include('19.00 USD')
        expect(tool.perform(tool_context, choice: none_number)).to eq(described_class::NONE_CHOSEN)
      end
    end

    it 'uses amount_captured rather than authorized amount for partially captured payments' do
      partial_capture = Stripe::Charge.construct_from(charge.to_hash.merge(amount: 6000, amount_captured: 3000, captured: true))
      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything).and_return(partial_capture)
      allow(Stripe::Refund).to receive(:create).and_return(
        Stripe::Refund.construct_from(id: 're_partial', amount: 3000, currency: 'usd', charge: 'ch_owned', status: 'succeeded')
      )

      tool.perform(tool_context, payment_id: 'ch_owned')
      expect(texts.last).to include('30.00 USD')
      customer_replies('yes')

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to include('Refunded 30.00 USD')
      expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_owned', amount: 3000), anything)
    end

    it 'aborts before calling Stripe::Refund.create if the customer cancels while Stripe::Charge.retrieve is running' do
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies('yes')
      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything) do
        customer_replies('Cancel it')
        charge
      end

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(Captain::Stripe::Refund::STALE_AUTHORIZATION)
      expect(Stripe::Refund).not_to have_received(:create)
    end

    it 'aborts before calling Stripe::Refund.create if a human takes over or an admin disables refunds during lookup' do
      conversation.update!(status: :pending)
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies('yes')
      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything) do
        conversation.open!
        charge
      end

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(Captain::Stripe::Refund::STALE_AUTHORIZATION)
      expect(Stripe::Refund).not_to have_received(:create)

      conversation.update!(status: :pending)
      tool.perform(tool_context, payment_id: 'ch_owned')
      customer_replies('yes')
      allow(Stripe::Charge).to receive(:retrieve).with('ch_owned', anything) do
        hook.update!(settings: hook.settings.merge('captain' => { 'enabled' => false, 'refund_limits' => nil }))
        charge
      end

      expect(tool.perform(tool_context, payment_id: 'ch_owned', confirmed: true)).to eq(Captain::Stripe::Refund::STALE_AUTHORIZATION)
      expect(Stripe::Refund).not_to have_received(:create)
    end
  end
end
