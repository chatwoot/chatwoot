require 'rails_helper'

RSpec.describe Captain::Assistant do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def stripe_tool_names
    described_class.find(assistant.id).agent.tools.map(&:name).grep(/stripe/)
  end

  def stripe_tool_ids
    described_class.find(assistant.id).available_tool_ids.grep(/stripe/)
  end

  before do
    account.enable_features!('captain_stripe', 'stripe_integration')
    allow(Integrations::Stripe::Oauth).to receive_messages(configured?: true, livemode?: false)
  end

  it 'has no Stripe tools for an account without the captain_stripe feature, even with saved Captain settings' do
    account.disable_features!('captain_stripe')
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               settings: { 'captain' => { 'enabled' => true } })

    expect(stripe_tool_names).to be_empty
    expect(stripe_tool_ids).to be_empty
  end

  it 'has no Stripe tools when stripe_integration is disabled, even with captain_stripe and a saved hook' do
    account.disable_features!('stripe_integration')
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               settings: { 'captain' => { 'enabled' => true } })

    expect(stripe_tool_names).to be_empty
    expect(stripe_tool_ids).to be_empty
  end

  it 'has no Stripe tools when Stripe OAuth is not configured, even with captain_stripe and a saved hook' do
    allow(Integrations::Stripe::Oauth).to receive(:configured?).and_return(false)
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               settings: { 'captain' => { 'enabled' => true } })

    expect(stripe_tool_names).to be_empty
    expect(stripe_tool_ids).to be_empty
  end

  it 'has no Stripe tools without a Stripe connection' do
    expect(stripe_tool_names).to be_empty
    expect(stripe_tool_ids).to be_empty
  end

  it 'has no Stripe tools until an admin lets Captain use the connection' do
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox')

    expect(stripe_tool_names).to be_empty
  end

  it 'has the read Stripe tools once Captain is allowed to use an enabled connection' do
    hook = create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                                      settings: { 'captain' => { 'enabled' => true } })

    expect(stripe_tool_names).to match_array(%w[stripe_find_customer stripe_payment_list stripe_invoice_list stripe_subscription_list]
                                               .map { |id| "captain--tools--#{id}" })
    expect(stripe_tool_ids.size).to eq(4)

    hook.prompt_reauthorization!
    expect(stripe_tool_names).to be_empty

    hook.reauthorized!
    expect(stripe_tool_ids.size).to eq(4)

    hook.disable
    expect(stripe_tool_names).to be_empty
  ensure
    hook&.reauthorized!
  end

  it 'respects disabled read tools and adds the refund tool only once refund limits are saved' do
    limits = { 'max_amounts' => { 'usd' => 5000 }, 'max_payment_age_days' => 30, 'max_refunds' => 2, 'refund_period_days' => 30 }
    hook = create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                                      settings: { 'captain' => { 'enabled' => true,
                                                                 'disabled_tools' => %w[stripe_invoice_list stripe_subscription_list] } })

    expect(stripe_tool_names).to match_array(%w[stripe_find_customer stripe_payment_list].map { |id| "captain--tools--#{id}" })
    expect(stripe_tool_ids).to match_array(%w[stripe_find_customer stripe_payment_list])

    hook.update!(settings: { 'captain' => { 'enabled' => true, 'disabled_tools' => ['stripe_invoice_list'], 'refund_limits' => limits } })
    expect(stripe_tool_names).to match_array(%w[stripe_find_customer stripe_payment_list stripe_subscription_list stripe_refund_payment]
                                               .map { |id| "captain--tools--#{id}" })

    hook.update!(settings: { 'captain' => { 'enabled' => true, 'disabled_tools' => Captain::Stripe::Settings::READ_TOOL_IDS } })
    expect(stripe_tool_names).to be_empty
    expect(described_class.find(assistant.id).integration_tools_enabled?('stripe')).to be(false)
  end

  it 'refuses a disabled read tool at runtime without calling Stripe' do
    inbox = create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    tool_context = Struct.new(:state).new({ conversation: { id: conversation.id } })
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.hour.from_now.to_i }.to_json,
                               settings: { 'captain' => { 'enabled' => true, 'disabled_tools' => ['stripe_invoice_list'] } })
    allow(Integrations::Stripe::Oauth).to receive(:livemode?).and_return(false)
    allow(Stripe::Customer).to receive(:list)

    result = Captain::Tools::StripeInvoiceListTool.new(assistant).perform(tool_context)

    expect(result).to eq(Captain::Tools::StripeBaseTool::TOOL_DISABLED)
    expect(Stripe::Customer).not_to have_received(:list)
  end

  it 'keeps private hosted invoice URLs out of invoice tool results, INFO logs, and captured agent sessions' do
    inbox = create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    result_message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, content: 'You owe $60.')
    tool_context = Struct.new(:state).new({ conversation: { id: conversation.id } })
    marker_url = 'https://invoice.stripe.com/i/private-marker-url-999'

    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.hour.from_now.to_i }.to_json,
                               settings: { 'captain' => { 'enabled' => true } })
    allow(Captain::ParamSources).to receive(:verified_email).with(conversation).and_return('jane@example.com')
    allow(Stripe::Customer).to receive_messages(
      list: Stripe::ListObject.construct_from(data: [Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com')]),
      search: Stripe::ListObject.construct_from(data: [])
    )
    allow(Stripe::Invoice).to receive(:list).and_return(
      Stripe::ListObject.construct_from(
        data: [Stripe::Invoice.construct_from(id: 'in_1', number: 'INV-9', status: 'open', total: 6000, amount_due: 6000,
                                              amount_paid: 0, amount_remaining: 6000, currency: 'usd', created: 1_790_000_000,
                                              hosted_invoice_url: marker_url)]
      )
    )

    tool_output = Captain::Tools::StripeInvoiceListTool.new(assistant).perform(tool_context)
    expect(tool_output).not_to include(marker_url)

    run_result = instance_double(
      Agents::RunResult,
      success?: true,
      output: { 'response' => 'You owe $60.', 'response_parts' => [{ 'text' => 'You owe $60.', 'citation_indexes' => [] }] },
      context: {
        current_agent: 'Billing',
        captain_v2_handoff_tool_called: false,
        conversation_history: [
          { role: 'user', content: 'How much do I owe?' },
          { role: 'tool', content: tool_output },
          { role: 'assistant', content: 'You owe $60.' }
        ]
      }
    )

    logged_messages = []
    allow(Rails.logger).to receive(:info) { |msg| logged_messages << msg.to_s }

    runner = Object.new.extend(Captain::Assistant::AgentRunResponse)
    runner.instance_variable_set(:@assistant, assistant)
    runner.send(:process_agent_result, run_result)
    expect(logged_messages.join("\n")).not_to include(marker_url)
    expect(logged_messages.join("\n")).not_to include('INV-9')

    Captain::Assistant::SessionCaptureService.new(
      assistant: assistant, conversation: conversation, run_result: run_result, result_message: result_message, credits_consumed: 1
    ).capture
    expect(Captain::AgentSession.last.run_context.to_json).not_to include(marker_url)
  end

  it 'includes truncation metadata and guidance in StripeSubscriptionListTool when more subscriptions exist' do
    inbox = create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    tool_context = Struct.new(:state).new({ conversation: { id: conversation.id } })
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                               access_token: { access_token: 'token', refresh_token: 'refresh', expires_at: 1.hour.from_now.to_i }.to_json,
                               settings: { 'captain' => { 'enabled' => true } })
    allow(Captain::ParamSources).to receive(:verified_email).with(conversation).and_return('jane@example.com')
    allow(Stripe::Customer).to receive_messages(
      list: Stripe::ListObject.construct_from(data: [Stripe::Customer.construct_from(id: 'cus_jane', email: 'jane@example.com')]),
      search: Stripe::ListObject.construct_from(data: [])
    )
    allow(Stripe::Subscription).to receive(:list).and_return(
      Stripe::ListObject.construct_from(data: [], has_more: true)
    )

    payload = JSON.parse(Captain::Tools::StripeSubscriptionListTool.new(assistant).perform(tool_context))
    expect(payload['has_more']).to be(true)
    expect(payload['note']).to be_present
  end

  it 'refuses to call Stripe with a replacement account token when the hook is reconnected before credential reload' do
    inbox = create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    hook = create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_a',
                                      access_token: { access_token: 'tok_a', refresh_token: 'ref_a',
                                                      expires_at: 30.seconds.from_now.to_i }.to_json,
                                      settings: { 'livemode' => false, 'captain' => { 'enabled' => true } })
    session = Captain::Stripe::Session.new(assistant: assistant, conversation: conversation, tool_id: 'stripe_invoice_list')
    expect(session.settings.tool_enabled?('stripe_invoice_list')).to be(true)

    hook.update!(
      reference_id: 'acct_b',
      access_token: { access_token: 'tok_b', refresh_token: 'ref_b', expires_at: 1.hour.from_now.to_i }.to_json,
      settings: { 'livemode' => false }
    )
    allow(Stripe::Customer).to receive(:list)

    expect { session.options }.to raise_error(Captain::Stripe::Refused, Captain::Stripe::Session::NOT_CONNECTED)
    expect(Stripe::Customer).not_to have_received(:list)
  end

  it 'refuses to call Stripe when the assistant access is revoked before credential reload' do
    inbox = create(:inbox, account: account)
    conversation = create(:conversation, account: account, inbox: inbox)
    hook = create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_a',
                                      access_token: { access_token: 'tok_a', refresh_token: 'ref_a',
                                                      expires_at: 30.seconds.from_now.to_i }.to_json,
                                      settings: { 'livemode' => false, 'captain' => { 'enabled' => true } })
    session = Captain::Stripe::Session.new(assistant: assistant, conversation: conversation, tool_id: 'stripe_invoice_list')
    expect(session.settings.tool_enabled?('stripe_invoice_list')).to be(true)

    hook.update!(
      access_token: { access_token: 'tok_a2', refresh_token: 'ref_a2', expires_at: 1.hour.from_now.to_i }.to_json,
      settings: { 'livemode' => false, 'captain' => { 'enabled' => true, 'assistants' => { assistant.id.to_s => { 'access' => 'none' } } } }
    )

    expect { session.options }.to raise_error(Captain::Stripe::Refused, Captain::Stripe::Session::NOT_CONNECTED)
  end

  describe 'access set for one assistant' do
    let(:limits) { { 'max_amounts' => { 'usd' => 5000 }, 'max_payment_age_days' => 30, 'max_refunds' => 2, 'refund_period_days' => 30 } }
    let(:read_tools) { Captain::Stripe::Settings::READ_TOOL_IDS }
    let(:custom) { create(:captain_assistant, account: account) }
    let(:billing_only) { create(:captain_assistant, account: account) }
    let(:no_access) { create(:captain_assistant, account: account) }
    let(:entries) do
      { custom.id.to_s => { 'access' => 'custom', 'refund_limits' => limits.merge('max_amounts' => { 'usd' => 2000 }) },
        billing_only.id.to_s => { 'access' => 'billing_only' },
        no_access.id.to_s => { 'access' => 'none' },
        '999999' => { 'access' => 'none' } }
    end

    def tools_of(record)
      described_class.find(record.id).available_tool_ids.grep(/stripe/)
    end

    def connect(defaults)
      create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                                 settings: { 'captain' => defaults.merge('assistants' => entries) })
    end

    it 'gives each assistant the tools of its own choice' do
      connect('enabled' => true, 'disabled_tools' => ['stripe_invoice_list'], 'refund_limits' => limits)
      enabled_read_tools = read_tools - ['stripe_invoice_list']

      expect(tools_of(assistant)).to match_array(enabled_read_tools + ['stripe_refund_payment'])
      expect(tools_of(custom)).to match_array(enabled_read_tools + ['stripe_refund_payment'])
      expect(tools_of(billing_only)).to match_array(enabled_read_tools)
      expect(tools_of(no_access)).to be_empty
      expect(described_class.find(no_access.id).integration_tools_enabled?('stripe')).to be(false)
      expect(Captain::Stripe::Settings.for(custom).refund_limits['max_amounts']).to eq('usd' => 2000)
      expect(Captain::Stripe::Settings.for(assistant).refund_limits['max_amounts']).to eq('usd' => 5000)
    end

    it 'lets an assistant with custom limits refund when the account defaults have no limits' do
      connect('enabled' => true)

      expect(tools_of(assistant)).to match_array(read_tools)
      expect(tools_of(custom)).to match_array(read_tools + ['stripe_refund_payment'])
    end

    it 'gives no assistant Stripe tools when the account defaults are off' do
      connect('enabled' => false)

      [assistant, custom, billing_only, no_access].each { |record| expect(tools_of(record)).to be_empty }
    end

    it 'gives no assistant Stripe tools for an account without the captain_stripe feature' do
      connect('enabled' => true, 'refund_limits' => limits)
      account.disable_features!('captain_stripe')

      [assistant, custom, billing_only].each { |record| expect(tools_of(record)).to be_empty }
    end
  end
end
