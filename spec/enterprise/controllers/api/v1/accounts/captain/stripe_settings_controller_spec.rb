require 'rails_helper'

RSpec.describe 'Captain Stripe settings API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:hook) { create(:integrations_hook, app_id: 'stripe', account: account, reference_id: 'acct_sandbox', settings: { 'livemode' => false }) }
  let(:path) { "/api/v1/accounts/#{account.id}/captain/stripe_settings" }
  let(:limits) { { max_amounts: { usd: 5000, jpy: 8000 }, max_payment_age_days: 30, max_refunds: 2, refund_period_days: 30 } }

  def hook_audits
    Enterprise::AuditLog.where(auditable_type: 'Integrations::Hook')
  end

  def save(params, user: admin)
    put path, params: params, headers: user.create_new_auth_token, as: :json
  end

  before do
    account.enable_features!('captain_stripe', 'stripe_integration')
    allow(Integrations::Stripe::Oauth).to receive(:configured?).and_return(true)
  end

  it 'is not found and saves nothing for an account without the captain_stripe feature' do
    account.disable_features!('captain_stripe')

    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    expect { save({ enabled: true, refund_limits: limits }) }.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:not_found)
    expect(hook.reload.settings).not_to have_key('captain')
  end

  it 'is not found and saves nothing when stripe_integration is disabled' do
    account.disable_features!('stripe_integration')

    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    expect { save({ enabled: true, refund_limits: limits }) }.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:not_found)
    expect(hook.reload.settings).not_to have_key('captain')
  end

  it 'is not found and saves nothing when Stripe OAuth is not configured' do
    allow(Integrations::Stripe::Oauth).to receive(:configured?).and_return(false)

    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    expect { save({ enabled: true, refund_limits: limits }) }.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:not_found)
    expect(hook.reload.settings).not_to have_key('captain')
  end

  it 'starts with Captain off, no disabled tools and no refund limits' do
    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body).to include('enabled' => false, 'disabled_tools' => [], 'refund_limits' => nil)
    expect(response.parsed_body['policy_revision']).to be_present
  end

  it 'saves disabled tools alongside the other Captain settings' do
    save({ enabled: true, disabled_tools: %w[stripe_invoice_list stripe_subscription_list], refund_limits: nil })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      'enabled' => true, 'disabled_tools' => %w[stripe_invoice_list stripe_subscription_list], 'refund_limits' => nil
    )
    expect(hook.reload.settings['captain']['disabled_tools']).to eq(%w[stripe_invoice_list stripe_subscription_list])
  end

  it 'saves the limits next to the connection settings and records the change in the audit log' do
    expect { save({ enabled: true, refund_limits: limits }) }.to change(hook_audits, :count).by(1)

    expect(response).to have_http_status(:ok)
    expect(hook.reload.settings).to include('livemode' => false)
    expect(hook.settings['captain']).to eq('enabled' => true, 'refund_limits' => limits.deep_stringify_keys)
    audit = hook_audits.last
    expect(audit).to have_attributes(auditable_type: 'Integrations::Hook', auditable_id: hook.id, associated_id: account.id, user_id: admin.id)
    expect(audit.audited_changes['captain_stripe_settings']).to eq([nil, hook.settings['captain']])
  end

  it 'turns refunds off when the limits are cleared' do
    save({ enabled: true, refund_limits: limits })
    save({ enabled: true, refund_limits: nil })

    expect(Captain::Stripe::Settings.new(hook.reload).refund_limits).to be_nil
  end

  it 'merges partial updates so updating billing tools does not overwrite a concurrent refund change' do
    save({ enabled: true, refund_limits: limits })
    save({ refund_limits: nil })
    save({ disabled_tools: ['stripe_invoice_list'] })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      'enabled' => true, 'disabled_tools' => ['stripe_invoice_list'], 'refund_limits' => nil
    )
    expect(Captain::Stripe::Settings.new(hook.reload).refund_limits).to be_nil
  end

  it 'applies single-tool delta updates so concurrent admins disabling different tools keep both disabled' do
    save({ enabled: true })
    save({ tool: { id: 'stripe_payment_list', enabled: false } })
    save({ tool: { id: 'stripe_invoice_list', enabled: false } })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['disabled_tools']).to contain_exactly('stripe_payment_list', 'stripe_invoice_list')
    expect(hook.reload.settings['captain']['disabled_tools']).to contain_exactly('stripe_payment_list', 'stripe_invoice_list')
  end

  it 'rejects a stale edit of refund limits with 409 after another admin disabled refunds' do
    save({ enabled: true, refund_limits: limits })
    revision = response.parsed_body['policy_revision']
    save({ refund_limits: nil })

    expect do
      save({ refund_limits: limits.merge(max_payment_age_days: 14), refund_limits_action: 'edit', expected_revision: revision })
    end.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body['settings']).to include('enabled' => true, 'refund_limits' => nil)
    expect(Captain::Stripe::Settings.new(hook.reload).refund_limits).to be_nil
  end

  it 'rejects a settings save targeting a previous Stripe connection with 409 and leaves the replacement disabled' do
    get path, headers: admin.create_new_auth_token
    stale_hook_id = response.parsed_body['hook_id']
    stale_account_id = response.parsed_body['stripe_account_id']
    stale_mode = response.parsed_body['mode']

    hook.update!(reference_id: 'acct_replacement', settings: { 'livemode' => false, 'connected_at' => Time.current.iso8601 })

    expect do
      save({
             enabled: true,
             expected_hook_id: stale_hook_id,
             expected_stripe_account_id: stale_account_id,
             expected_mode: stale_mode
           })
    end.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body['settings']).to include('enabled' => false, 'stripe_account_id' => 'acct_replacement')
    expect(Captain::Stripe::Settings.new(hook.reload).enabled?).to be(false)
  end

  it 'locks the Stripe hook in the OAuth callback so a reconnect reads fresh disabled settings' do
    save({ enabled: true })
    save({ enabled: false })
    expect(Captain::Stripe::Settings.new(hook.reload).enabled?).to be(false)

    token = instance_double(
      OAuth2::AccessToken,
      token: 'tok_new',
      refresh_token: 'ref_new',
      params: { 'stripe_user_id' => 'acct_sandbox', 'livemode' => false }
    )
    controller = Stripe::CallbacksController.new
    controller.instance_variable_set(:@account, account)
    controller.instance_variable_set(:@livemode, false)
    hooks_relation = account.hooks
    allow(account).to receive(:hooks).and_return(hooks_relation)
    allow(hooks_relation).to receive(:lock).and_call_original

    controller.send(:save_connection, token)

    expect(hooks_relation).to have_received(:lock)
    expect(Captain::Stripe::Settings.new(hook.reload).enabled?).to be(false)
    expect(hook_audits.last.audited_changes['captain_stripe_settings'].last['enabled']).to be(false)
  end

  it 'clears refund limits when billing access is turned off and rejects limits while billing is off' do
    save({ enabled: true, refund_limits: limits })
    save({ enabled: false })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('enabled' => false, 'disabled_tools' => [], 'refund_limits' => nil)

    save({ refund_limits: limits })
    expect(response).to have_http_status(:unprocessable_entity)
    expect(Captain::Stripe::Settings.new(hook.reload).refund_limits).to be_nil
  end

  it 'clears and audits Captain settings when reconnecting to a different Stripe account, but keeps them for the same account' do
    save({ enabled: true, refund_limits: limits })
    saved_captain_settings = hook.reload.settings['captain']

    expect { hook.update!(settings: hook.settings.merge('connected_at' => Time.current.iso8601)) }
      .not_to change(hook_audits, :count)
    expect(hook.reload.settings['captain']).to eq(saved_captain_settings)

    expect { hook.update!(reference_id: 'acct_other', settings: hook.settings.merge('connected_at' => Time.current.iso8601)) }
      .to change(hook_audits, :count).by(1)
    expect(hook.reload.settings).not_to have_key('captain')
    expect(hook_audits.last.audited_changes['captain_stripe_settings']).to eq([saved_captain_settings, nil])
  end

  it 'rejects unknown keys with 422 without changing permissions or creating an audit row' do
    save({ enabled: true, disabled_tools: ['stripe_invoice_list'] })

    expect { save({ enabled: true, disabled_tool: ['stripe_payment_list'] }) }.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(hook.reload.settings['captain']).to eq('enabled' => true, 'disabled_tools' => ['stripe_invoice_list'])
  end

  it 'rejects null elements inside disabled_tools with 422 without clearing saved exclusions or creating an audit row' do
    save({ enabled: true, disabled_tools: ['stripe_invoice_list'] })

    expect do
      put path, params: '{"disabled_tools":[null]}',
                headers: admin.create_new_auth_token.merge('CONTENT_TYPE' => 'application/json')
    end.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(hook.reload.settings['captain']).to eq('enabled' => true, 'disabled_tools' => ['stripe_invoice_list'])
  end

  it 'rejects a non-object JSON payload with 422 without creating an audit row' do
    save({ enabled: true, disabled_tools: ['stripe_invoice_list'] })

    expect do
      put path, params: '[]', headers: admin.create_new_auth_token.merge('CONTENT_TYPE' => 'application/json')
    end.not_to change(hook_audits, :count)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(hook.reload.settings['captain']).to eq('enabled' => true, 'disabled_tools' => ['stripe_invoice_list'])
  end

  it 'does not let an agent read or change the settings' do
    get path, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    save({ enabled: true }, user: agent)
    expect(response).to have_http_status(:unauthorized)
    expect(hook.reload.settings).not_to have_key('captain')
  end

  it 'returns not found when Stripe is not connected' do
    hook.destroy!
    get path, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end

  [
    ['an array of limits', { enabled: true, refund_limits: [1] }],
    ['a number for the limits', { enabled: true, refund_limits: 5 }],
    ['an empty string for the limits', { enabled: true, refund_limits: '' }],
    ['a string for enabled', { enabled: 'yes' }],
    ['a string for disabled_tools', { enabled: true, disabled_tools: 'stripe_invoice_list' }],
    ['a non-string inside disabled_tools', { enabled: true, disabled_tools: [123] }],
    ['an unknown tool in disabled_tools', { enabled: true, disabled_tools: ['stripe_unknown_tool'] }],
    ['the refund tool in disabled_tools', { enabled: true, disabled_tools: ['stripe_refund_payment'] }],
    ['a missing limit', { enabled: true, refund_limits: { max_amounts: { usd: 5000 }, max_refunds: 2, refund_period_days: 30 } }],
    ['an unknown limit', { enabled: true, refund_limits: { max_amounts: { usd: 5000 }, max_payment_age_days: 30, max_refunds: 2,
                                                           refund_period_days: 30, max_everything: 1 } }],
    ['an amount sent as text', { enabled: true, refund_limits: { max_amounts: { usd: '5000' }, max_payment_age_days: 30, max_refunds: 2,
                                                                 refund_period_days: 30 } }],
    ['a nested amount', { enabled: true, refund_limits: { max_amounts: { usd: { value: 1 } }, max_payment_age_days: 30, max_refunds: 2,
                                                          refund_period_days: 30 } }],
    ['no currency', { enabled: true, refund_limits: { max_amounts: {}, max_payment_age_days: 30, max_refunds: 2, refund_period_days: 30 } }],
    ['a currency that is not a code', { enabled: true, refund_limits: { max_amounts: { dollars: 5000 }, max_payment_age_days: 30, max_refunds: 2,
                                                                        refund_period_days: 30 } }],
    ['a zero refund count', { enabled: true, refund_limits: { max_amounts: { usd: 5000 }, max_payment_age_days: 30, max_refunds: 0,
                                                              refund_period_days: 30 } }],
    ['a fractional number of days', { enabled: true, refund_limits: { max_amounts: { usd: 5000 }, max_payment_age_days: 1.5, max_refunds: 2,
                                                                      refund_period_days: 30 } }]
  ].each do |name, params|
    it "rejects #{name} with a 422 and saves nothing" do
      save(params)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(hook.reload.settings).not_to have_key('captain')
    end
  end
end
