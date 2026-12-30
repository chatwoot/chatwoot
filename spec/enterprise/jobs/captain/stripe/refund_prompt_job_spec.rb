require 'rails_helper'

RSpec.describe Captain::Stripe::RefundPromptJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:tool) { Captain::Tools::StripeRefundPaymentTool.new(assistant) }
  let(:tool_context) { Struct.new(:state).new({ conversation: { id: conversation.id } }) }
  let(:limits) { { 'max_amounts' => { 'usd' => 5000 }, 'max_payment_age_days' => 30, 'max_refunds' => 2, 'refund_period_days' => 30 } }
  let(:charges) { [charge('ch_first', 2900), charge('ch_second', 1200)] }
  let!(:hook) do
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.hour.from_now.to_i }.to_json,
                               settings: { 'captain' => { 'enabled' => true, 'refund_limits' => limits } })
  end

  def charge(id, amount, attributes = {})
    Stripe::Charge.construct_from({ id: id, customer: 'cus_jane', amount: amount, amount_refunded: 0, currency: 'usd', status: 'succeeded',
                                    paid: true, refunded: false, disputed: false, created: 2.days.ago.to_i, description: 'Extra seat',
                                    refunds: { data: [], has_more: false } }.merge(attributes))
  end

  def stripe_list(records)
    list = Stripe::ListObject.construct_from(data: records, has_more: false)
    allow(list).to receive(:auto_paging_each) { |&block| records.each(&block) }
    list
  end

  def prompt
    conversation.messages.where(content_type: :input_select).last
  end

  def tap_button(message, title: nil, value: nil)
    value ||= message.items.find { |item| item['title'].include?(title) }['value']
    message.update!(submitted_values: [{ title: 'anything', value: value }])
    described_class.perform_now(message)
  end

  before do
    account.enable_features!('captain_stripe', 'stripe_integration')
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    account.enable_features!('captain_integration')
    allow(Integrations::Stripe::Oauth).to receive_messages(configured?: true, livemode?: false)
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return('jane@example.com')
    customer = Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com')
    allow(Stripe::Customer).to receive_messages(list: stripe_list([customer]), search: stripe_list([]))
    allow(Stripe::Charge).to receive(:retrieve) { |id, _| charges.find { |record| record.id == id } }
    allow(Stripe::Charge).to receive(:list) { stripe_list(charges) }
    allow(Stripe::Refund).to receive(:create) do |params, _|
      Stripe::Refund.construct_from(id: 're_1', amount: params[:amount], currency: 'usd', charge: params[:charge], status: 'succeeded')
    end
    allow(Captain::Conversation::ResponseBuilderJob).to receive(:perform_later)
  end

  after do
    hook.reauthorized!
    Redis::Alfred.scan_each(match: 'CAPTAIN::STRIPE::*') { |key| Redis::Alfred.delete(key) }
  end

  it 'never sends a refund from the tool in the widget, with or without a payment ID' do
    expect(tool.perform(tool_context)).to eq(Captain::Tools::StripeRefundPaymentTool::BUTTONS_SHOWN)
    expect(tool.perform(tool_context, payment_id: 'ch_first')).to eq(Captain::Tools::StripeRefundPaymentTool::BUTTONS_SHOWN)

    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'asks which payment, then asks to confirm, and refunds only on the confirm tap' do
    tool.perform(tool_context)
    pick = prompt
    expect(pick.items.pluck('title')).to match([include('29.00 USD', 'Extra seat'), include('12.00 USD'), 'None of these'])
    expect(pick.to_json).not_to include('ch_first', 'ch_second')

    tap_button(pick, title: '12.00 USD')
    confirm = prompt
    expect(confirm.content).to include('12.00 USD', 'cannot be undone')
    expect(Stripe::Refund).not_to have_received(:create)

    tap_button(confirm, title: 'Yes, refund 12.00 USD')
    expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_second', amount: 1200), anything)
    expect(conversation.messages.where(private: false).last.content).to include('Your refund of 12.00 USD is on its way')
    expect(conversation.messages.where(private: true).last.content).to include('ch_second', 're_1')
  end

  it 'adds the time of day to buttons that would read the same, and keeps it on the confirmation' do
    paid_at = 2.days.ago.beginning_of_hour.to_i
    charges.replace([charge('ch_first', 1200, created: paid_at), charge('ch_second', 1200, created: paid_at + 300),
                     charge('ch_third', 2900, created: paid_at)])
    tool.perform(tool_context)

    titles = prompt.items.pluck('title')
    expect(titles.uniq.size).to eq(4)
    expect(titles[1]).to include(Time.at(paid_at + 300).utc.strftime('at %H:%M UTC'))
    expect(titles[2]).not_to include('UTC')
    tap_button(prompt, value: prompt.items[1]['value'])
    expect(prompt.content).to include(titles[1])
  end

  it 'still asks which payment when the rules leave only one, because the customer may mean one that was left out' do
    charges[1] = charge('ch_large', 9900)
    tool.perform(tool_context)

    expect(prompt.content).to include('1 payment I can refund')
    expect(prompt.items.pluck('title')).to match([include('29.00 USD'), 'None of these'])

    tap_button(prompt, title: 'None of these')
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'shows no buttons for a payment the model named that is over the limit' do
    charges.push(charge('ch_large', 9900))

    expect(tool.perform(tool_context, payment_id: 'ch_large')).not_to eq(Captain::Tools::StripeRefundPaymentTool::BUTTONS_SHOWN)
    expect(prompt).to be_nil
  end

  it 'offers only payments that pass the refund rules' do
    charges.push(charge('ch_large', 9900), charge('ch_old', 1000, created: 60.days.ago.to_i))
    tool.perform(tool_context)

    expect(prompt.items.size).to eq(3)
  end

  it 'refunds nothing for a value that is not a button of the prompt' do
    tool.perform(tool_context, payment_id: 'ch_first')

    tap_button(prompt, value: 'ch_first')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('expired')
  end

  it 'refunds nothing for malformed submitted values' do
    [[{ value: { nested: true } }], [{ value: 12 }], [[]], [{}]].each do |submitted|
      tool.perform(tool_context, payment_id: 'ch_first')
      message = prompt
      message.update!(submitted_values: submitted)

      expect { described_class.perform_now(message) }.not_to raise_error
      expect(message.reload.additional_attributes).to include(Captain::Stripe::RefundPrompt::ANSWERED => true)
    end
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'refunds nothing when the prompt was used up before this tap could take it' do
    tool.perform(tool_context, payment_id: 'ch_first')
    # What Redis answers when the key changed or was deleted between the read and the delete
    allow(Redis::Alfred).to receive(:delete_if_equals).and_return('OK')

    tap_button(prompt, title: 'Yes')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('expired')
  end

  it 'asks the admin to reconnect Stripe when Stripe rejects the connection on a confirm tap' do
    tool.perform(tool_context, payment_id: 'ch_first')
    allow(Stripe::Refund).to receive(:create).and_raise(Stripe::AuthenticationError.new('revoked'))

    tap_button(prompt, title: 'Yes')

    expect(hook.reload).to be_reauthorization_required
    expect(conversation.messages.last.content).to include('I cannot make that refund here')
  end

  it 'refunds once when the confirm button is tapped twice' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt

    2.times { tap_button(confirm, title: 'Yes') }

    expect(Stripe::Refund).to have_received(:create).once
  end

  it 'refunds nothing and asks which payment again when the customer declines the confirmation' do
    tool.perform(tool_context, payment_id: 'ch_first')

    tap_button(prompt, title: 'No, pick another payment')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(prompt.items.pluck('title')).to match([include('29.00 USD'), include('12.00 USD'), 'None of these'])
  end

  it 'lets Captain reply when the customer wants none of the payments' do
    tool.perform(tool_context)

    tap_button(prompt, title: 'None of these')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(Captain::Conversation::ResponseBuilderJob).to have_received(:perform_later).with(conversation, assistant)
    history = Captain::Conversation::MessageHistoryBuilderService.new(conversation: conversation).perform
    expect(history.last).to eq(content: 'None of these', role: 'user')
  end

  it 'refunds nothing after the prompt expired' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    Redis::Alfred.delete(Captain::Stripe::RefundPrompt.key(confirm))

    tap_button(confirm, title: 'Yes')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('expired')
  end

  it 'tells the customer their email verification expired when it lapses before they confirm' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return(nil)

    tap_button(confirm, title: 'Yes')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('email verification has expired')
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'tells the customer their email verification expired when it lapses before they pick a payment' do
    tool.perform(tool_context)
    pick = prompt
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return(nil)

    tap_button(pick, title: '12.00 USD')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('email verification has expired')
    expect(conversation.messages.last).not_to be_input_select
  end

  it 'lets Captain reply when email verification lapsed before declining a confirmation' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    allow(Captain::ParamSources).to receive(:stored_verified_email).and_return(nil)

    tap_button(confirm, title: 'No, pick another payment')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(Captain::Conversation::ResponseBuilderJob).to have_received(:perform_later).with(conversation, assistant)
  end

  it 'applies the limits of the assistant of the inbox when the customer taps, not the account defaults' do
    tool.perform(tool_context)
    pick = prompt
    captain = hook.settings['captain']
    custom = { 'access' => 'custom', 'refund_limits' => limits.merge('max_amounts' => { 'usd' => 2000 }) }
    hook.update!(settings: { 'captain' => captain.merge('assistants' => { assistant.id.to_s => custom }) })

    tap_button(pick, title: '29.00 USD')
    expect(conversation.messages.last.content).to include('I cannot make that refund here')

    tool.perform(tool_context)
    expect(prompt.items.pluck('title')).to match([include('12.00 USD'), 'None of these'])
    tap_button(prompt, title: '12.00 USD')
    expect(prompt.items.pluck('title')).to eq(['Yes, refund 12.00 USD', 'No, pick another payment'])

    hook.update!(settings: { 'captain' => captain.merge('assistants' => { assistant.id.to_s => { 'access' => 'billing_only' } }) })
    tap_button(prompt, title: 'Yes')
    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'tells the customer the result is unknown, without a reply from Captain, when Stripe does not answer the refund request' do
    allow(Stripe::Refund).to receive(:create).and_raise(Stripe::APIConnectionError.new('timeout'))
    tool.perform(tool_context, payment_id: 'ch_first')

    tap_button(prompt, title: 'Yes')

    expect(conversation.messages.last.content).to include('I do not know yet whether this refund went through')
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'says the payment was already refunded when the customer confirms it a second time' do
    tool.perform(tool_context, payment_id: 'ch_first')
    first = prompt
    tap_button(first, title: 'Yes')
    second = Captain::Stripe::RefundPrompt.new(conversation: conversation, assistant: assistant).confirm(charges.first)

    tap_button(second, title: 'Yes')

    expect(conversation.messages.last.content).to include('already refunded in this conversation')
    expect(Stripe::Refund).to have_received(:create).once
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'checks the refund rules again when the customer confirms' do
    tool.perform(tool_context, payment_id: 'ch_first')
    charges[0] = charge('ch_first', 2900, disputed: true)

    tap_button(prompt, title: 'Yes')

    expect(Stripe::Refund).not_to have_received(:create)
    expect(conversation.messages.last.content).to include('I cannot make that refund here')
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'asks for fresh confirmation instead of refunding when the refundable amount changes after confirmation' do
    charges[0] = charge('ch_first', 2900, amount_refunded: 1000)
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    expect(confirm.content).to include('19.00 USD')

    charges[0] = charge('ch_first', 2900, amount_refunded: 0)
    tap_button(confirm, title: 'Yes, refund 19.00 USD')

    expect(Stripe::Refund).not_to have_received(:create)
    updated_confirm = prompt
    expect(updated_confirm.id).not_to eq(confirm.id)
    expect(updated_confirm.content).to include('changed to 29.00 USD')

    tap_button(updated_confirm, title: 'Yes, refund 29.00 USD')
    expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_first', amount: 2900), anything)
  end

  it 'reports non-succeeded Stripe refund statuses accurately instead of claiming money is on its way' do
    {
      'pending' => 'currently pending with Stripe',
      'requires_action' => 'Stripe needs more information from you',
      'failed' => 'could not complete your refund',
      'canceled' => 'could not complete your refund'
    }.each_with_index do |(status, expected_text), index|
      payment_id = "ch_status#{index}"
      charges.push(charge(payment_id, 1500))
      allow(Stripe::Refund).to receive(:create).and_return(
        Stripe::Refund.construct_from(id: "re_#{status}", amount: 1500, currency: 'usd', charge: payment_id, status: status)
      )

      tool.perform(tool_context, payment_id: payment_id)
      tap_button(prompt, title: 'Yes, refund 15.00 USD')

      customer_message = conversation.messages.where(private: false).last.content
      expect(customer_message).to include(expected_text)
      expect(customer_message).not_to include('is on its way')
      expect(conversation.messages.where(private: true).last.content).to include(payment_id, "re_#{status}", "Status: #{status}")
    end
  end

  it 'refuses from code, naming no payment, when the refund count is reached after the list was shown' do
    tool.perform(tool_context)
    hook.update!(settings: { 'captain' => { 'enabled' => true, 'refund_limits' => limits.merge('max_refunds' => 1) } })
    charges.push(charge('ch_refunded', 500, amount_refunded: 500, refunded: true,
                                            refunds: { data: [{ status: 'succeeded', created: 1.day.ago.to_i }], has_more: false }))

    tap_button(prompt, title: '12.00 USD')

    reply = conversation.messages.last
    expect(reply.content).to include('I cannot make that refund here')
    expect(reply.content).not_to include('USD')
    expect(reply).not_to be_input_select
    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
  end

  it 'shows no list when the customer already reached the refund count' do
    hook.update!(settings: { 'captain' => { 'enabled' => true, 'refund_limits' => limits.merge('max_refunds' => 1) } })
    charges.push(charge('ch_refunded', 500, amount_refunded: 500, refunded: true,
                                            refunds: { data: [{ status: 'succeeded', created: 1.day.ago.to_i }], has_more: false }))

    expect(tool.perform(tool_context)).to include('This customer has reached the number of refunds allowed')
    expect(prompt).to be_nil
  end

  it 'refunds nothing once an agent has taken the conversation' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    conversation.open!

    tap_button(confirm, title: 'Yes')

    expect(Stripe::Refund).not_to have_received(:create)
  end

  it 'still completes a confirmed refund tap after the last response credit was used' do
    tool.perform(tool_context)
    pick = prompt
    account.update!(limits: { 'captain_responses' => 1 }, custom_attributes: { 'captain_responses_usage' => 1 })
    expect(inbox.reload).not_to be_captain_active

    tap_button(pick, title: '12.00 USD')
    confirm = prompt
    expect(confirm.content).to include('12.00 USD', 'cannot be undone')

    tap_button(confirm, title: 'Yes, refund 12.00 USD')
    expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_second', amount: 1200), anything)
    expect(conversation.messages.where(private: false).last.content).to include('Your refund of 12.00 USD is on its way')
  end

  it 'hands off to an agent instead of silently stopping when declining a prompt with no response credits left' do
    tool.perform(tool_context)
    account.update!(limits: { 'captain_responses' => 1 }, custom_attributes: { 'captain_responses_usage' => 1 })
    expect(inbox.reload).not_to be_captain_active
    allow(Captain::ConversationEvents).to receive(:handed_off)

    tap_button(prompt, title: 'None of these')

    expect(Captain::Conversation::ResponseBuilderJob).not_to have_received(:perform_later)
    expect(conversation.reload).to be_open
    expect(conversation.messages.where(private: false).last.content).to include('Transferring to another agent')
    expect(Captain::ConversationEvents).to have_received(:handed_off).with(
      hash_including(conversation: conversation, assistant: assistant, reason_category: :usage_limit)
    )
  end

  it 'never includes raw Stripe payment IDs in StripePaymentListTool output' do
    result = JSON.parse(Captain::Tools::StripePaymentListTool.new(assistant).perform(tool_context))

    expect(result['payments'].size).to eq(2)
    expect(result['payments']).to all(satisfy { |payment| !payment.key?('payment_id') })
    expect(result.to_json).not_to include('ch_first', 'ch_second')
  end

  it 'queues the job when the visitor answers a prompt, and not for other message updates' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt

    listener = CaptainListener.instance
    event = Events::Base.new('message.updated', Time.zone.now, message: confirm)

    expect { listener.message_updated(event) }.not_to have_enqueued_job(described_class)
    confirm.update!(submitted_values: [{ value: 'x' }])
    expect { listener.message_updated(event) }.to have_enqueued_job(described_class).with(confirm)
  end

  it 'releases its claim on a transient Redis error before submission so a retry completes the refund' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    confirm_value = confirm.items.find { |item| item['title'].include?('Yes') }['value']
    confirm.update!(submitted_values: [{ title: 'Yes', value: confirm_value }])

    allow(Redis::Alfred).to receive(:get).and_raise(Redis::TimeoutError, 'timed out')
    expect { described_class.perform_now(confirm) }.to raise_error(Redis::TimeoutError)
    expect(confirm.reload.additional_attributes).not_to have_key(Captain::Stripe::RefundPrompt::ANSWERED)
    expect(confirm.additional_attributes).not_to have_key(described_class::CLAIM)
    expect(Stripe::Refund).not_to have_received(:create)

    allow(Redis::Alfred).to receive(:get).and_call_original
    described_class.perform_now(confirm.reload)

    expect(confirm.reload.additional_attributes).to include(Captain::Stripe::RefundPrompt::ANSWERED => true)
    expect(Stripe::Refund).to have_received(:create).once.with(hash_including(charge: 'ch_first', amount: 2900), anything)
    expect(conversation.messages.where(private: false).last.content).to include('Your refund of 29.00 USD is on its way')
  end

  it 'does not double-refund when a retry runs after an unknown Stripe outcome' do
    tool.perform(tool_context, payment_id: 'ch_first')
    confirm = prompt
    confirm_value = confirm.items.find { |item| item['title'].include?('Yes') }['value']
    confirm.update!(submitted_values: [{ title: 'Yes', value: confirm_value }])

    allow(Stripe::Refund).to receive(:create).and_raise(Faraday::TimeoutError, 'timeout')
    described_class.perform_now(confirm)

    expect(confirm.reload.additional_attributes).to include(Captain::Stripe::RefundPrompt::ANSWERED => true)
    expect(conversation.messages.where(private: false).last.content).to include('do not know yet')

    described_class.perform_now(confirm.reload)
    expect(Stripe::Refund).to have_received(:create).once
  end
end
