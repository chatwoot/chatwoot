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

  before { account.enable_features!('captain_stripe') }

  it 'has no Stripe tools for an account without the captain_stripe feature, even with saved Captain settings' do
    account.disable_features!('captain_stripe')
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
      connect('enabled' => false, 'refund_limits' => limits)

      [assistant, custom, billing_only, no_access].each { |record| expect(tools_of(record)).to be_empty }
    end

    it 'gives no assistant Stripe tools for an account without the captain_stripe feature' do
      connect('enabled' => true, 'refund_limits' => limits)
      account.disable_features!('captain_stripe')

      [assistant, custom, billing_only].each { |record| expect(tools_of(record)).to be_empty }
    end
  end
end
