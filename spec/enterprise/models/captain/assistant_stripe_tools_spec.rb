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

  it 'has no Stripe tools without a Stripe connection' do
    expect(stripe_tool_names).to be_empty
    expect(stripe_tool_ids).to be_empty
  end

  it 'has no Stripe tools until an admin lets Captain use the connection' do
    create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox')

    expect(stripe_tool_names).to be_empty
  end

  it 'has the Stripe tools once Captain is allowed to use an enabled connection' do
    hook = create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox',
                                      settings: { 'captain' => { 'enabled' => true } })

    expect(stripe_tool_names).to match_array(%w[stripe_find_customer stripe_payment_list stripe_invoice_list stripe_subscription_list
                                                stripe_refund_payment].map { |id| "captain--tools--#{id}" })
    expect(stripe_tool_ids.size).to eq(5)

    hook.prompt_reauthorization!
    expect(stripe_tool_names).to be_empty

    hook.reauthorized!
    expect(stripe_tool_ids.size).to eq(5)

    hook.disable
    expect(stripe_tool_names).to be_empty
  ensure
    hook&.reauthorized!
  end
end
