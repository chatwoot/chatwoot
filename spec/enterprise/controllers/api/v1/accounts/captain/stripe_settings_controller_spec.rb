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

    expect(response.parsed_body).to include('enabled' => false, 'disabled_tools' => [], 'refund_limits' => nil, 'assistants' => [])
    expect(response.parsed_body['policy_revision']).to be_present
  end

  it 'saves disabled tools alongside the other Captain settings' do
    save({ enabled: true, disabled_tools: %w[stripe_invoice_list stripe_subscription_list], refund_limits: nil })

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      'enabled' => true, 'disabled_tools' => %w[stripe_invoice_list stripe_subscription_list], 'refund_limits' => nil, 'assistants' => []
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

  describe 'access for one assistant' do
    let!(:assistant) { create(:captain_assistant, account: account, name: 'Billing bot') }
    let(:inbox) { create(:inbox, account: account, name: 'Website') }
    let(:custom_limits) { { max_amounts: { usd: 2000 }, max_payment_age_days: 7, max_refunds: 1, refund_period_days: 30 } }

    def save_access(params, assistant_id: assistant.id, user: admin)
      put "#{path}/assistants/#{assistant_id}", params: params, headers: user.create_new_auth_token, as: :json
    end

    def saved_entries
      hook.reload.settings.dig('captain', 'assistants')
    end

    it 'lists each assistant with its inboxes, following the account defaults until it has an entry' do
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['assistants']).to contain_exactly(
        include(
          'id' => assistant.id, 'name' => 'Billing bot', 'inboxes' => [{ 'id' => inbox.id, 'name' => 'Website' }],
          'access' => 'default', 'refund_limits' => nil, 'policy_revision' => be_present
        )
      )
    end

    it 'saves custom limits for the assistant, audits the change, and keeps them when the defaults are saved again' do
      save({ enabled: true, refund_limits: limits })

      expect { save_access({ access: 'custom', refund_limits: custom_limits }) }.to change(hook_audits, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['assistants'].first).to include('access' => 'custom', 'refund_limits' => custom_limits.deep_stringify_keys)
      expect(saved_entries).to eq(assistant.id.to_s => { 'access' => 'custom', 'refund_limits' => custom_limits.deep_stringify_keys })

      save({ enabled: true, refund_limits: nil })
      expect(saved_entries.keys).to eq([assistant.id.to_s])
      expect(hook.settings['captain']).to include('enabled' => true, 'refund_limits' => nil)
    end

    it 'keeps a change to the defaults that another request saved after this one loaded the settings' do
      save({ enabled: true, refund_limits: limits })
      controller = Api::V1::Accounts::Captain::StripeSettingsController
      # The other request must save between this request's load and its save, which only a hook inside the request can do
      allow_any_instance_of(controller).to receive(:set_hook).and_wrap_original do |original| # rubocop:disable RSpec/AnyInstance
        original.call
        other = Integrations::Hook.find(hook.id)
        other.update!(settings: other.settings.deep_merge('captain' => { 'disabled_tools' => ['stripe_invoice_list'] }))
      end

      save_access({ access: 'none' })

      expect(response).to have_http_status(:ok)
      expect(hook.reload.settings['captain']).to include('disabled_tools' => ['stripe_invoice_list'],
                                                         'assistants' => { assistant.id.to_s => { 'access' => 'none' } })
    end

    it 'rejects an assistant save targeting a previous Stripe connection with 409 and leaves the replacement untouched' do
      get path, headers: admin.create_new_auth_token
      stale_hook_id = response.parsed_body['hook_id']
      stale_account_id = response.parsed_body['stripe_account_id']
      stale_mode = response.parsed_body['mode']

      hook.update!(reference_id: 'acct_replacement', settings: { 'livemode' => false, 'connected_at' => Time.current.iso8601 })

      expect do
        save_access({
                      access: 'custom',
                      refund_limits: custom_limits,
                      expected_hook_id: stale_hook_id,
                      expected_stripe_account_id: stale_account_id,
                      expected_mode: stale_mode
                    })
      end.not_to change(hook_audits, :count)
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['settings']).to include('stripe_account_id' => 'acct_replacement', 'assistants' => be_an(Array))
      expect(hook.reload.settings).not_to have_key('captain')
    end

    it 'rejects a stale edit of custom assistant limits with 409 after another admin changed the assistant access' do
      save({ enabled: true })
      save_access({ access: 'custom', refund_limits: custom_limits })
      revision = response.parsed_body['assistants'].first['policy_revision']

      save_access({ access: 'billing_only' })

      expect do
        save_access({
                      access: 'custom',
                      refund_limits: custom_limits.merge(max_payment_age_days: 14),
                      expected_revision: revision
                    })
      end.not_to change(hook_audits, :count)
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['settings']['assistants'].first).to include('access' => 'billing_only', 'refund_limits' => nil)
      expect(saved_entries).to eq(assistant.id.to_s => { 'access' => 'billing_only' })
    end

    it 'saves billing only and no access without limits, and removes the entry for the account defaults' do
      save_access({ access: 'billing_only' })
      expect(saved_entries).to eq(assistant.id.to_s => { 'access' => 'billing_only' })

      save_access({ access: 'none' })
      expect(saved_entries).to eq(assistant.id.to_s => { 'access' => 'none' })

      save_access({ access: 'default' })
      expect(response).to have_http_status(:ok)
      expect(hook.reload.settings['captain']).not_to have_key('assistants')
    end

    it 'drops the entry of a deleted assistant on the next save and still reads the settings' do
      hook.update!(settings: hook.settings.merge('captain' => { 'enabled' => true, 'assistants' => { '999999' => { 'access' => 'none' } } }))

      get path, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['assistants'].pluck('access')).to eq(['default'])

      save_access({ access: 'billing_only' })
      expect(saved_entries.keys).to eq([assistant.id.to_s])
    end

    it 'is not found for an assistant of another account, or when stripe features are disabled' do
      save_access({ access: 'none' }, assistant_id: create(:captain_assistant).id)
      expect(response).to have_http_status(:not_found)

      account.disable_features!('captain_stripe')
      save_access({ access: 'none' })
      expect(response).to have_http_status(:not_found)

      account.enable_features!('captain_stripe')
      account.disable_features!('stripe_integration')
      save_access({ access: 'none' })
      expect(response).to have_http_status(:not_found)
      expect(hook.reload.settings).not_to have_key('captain')
    end

    it 'does not let an agent change the access' do
      save_access({ access: 'none' }, user: agent)

      expect(response).to have_http_status(:unauthorized)
      expect(hook.reload.settings).not_to have_key('captain')
    end

    it 'rejects a non-object JSON payload or direct assistants key on defaults update with 422' do
      expect do
        put "#{path}/assistants/#{assistant.id}", params: '[]',
                                                  headers: admin.create_new_auth_token.merge('CONTENT_TYPE' => 'application/json')
      end.not_to change(hook_audits, :count)
      expect(response).to have_http_status(:unprocessable_entity)

      expect { save({ enabled: true, assistants: { assistant.id.to_s => { access: 'none' } } }) }.not_to change(hook_audits, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(hook.reload.settings).not_to have_key('captain')
    end

    [
      ['no access value', {}],
      ['an unknown access value', { access: 'everything' }],
      ['an unknown top-level key', { access: 'none', extra: true }],
      ['an empty string for access', { access: '' }],
      ['a number for access', { access: 1 }],
      ['an array for access', { access: ['none'] }],
      ['a nested object for access', { access: { value: 'none' } }],
      ['custom access without limits', { access: 'custom' }],
      ['an empty string for custom limits', { access: 'custom', refund_limits: '' }],
      ['a number for custom limits', { access: 'custom', refund_limits: 5 }],
      ['an array for custom limits', { access: 'custom', refund_limits: [1] }],
      ['custom limits with a nested amount', { access: 'custom', refund_limits: { max_amounts: { usd: { value: 1 } }, max_payment_age_days: 7,
                                                                                  max_refunds: 1, refund_period_days: 30 } }],
      ['custom limits with a missing limit', { access: 'custom', refund_limits: { max_amounts: { usd: 2000 }, max_refunds: 1 } }],
      ['limits sent with default access', { access: 'default', refund_limits: { max_amounts: { usd: 2000 }, max_payment_age_days: 7,
                                                                                max_refunds: 1, refund_period_days: 30 } }],
      ['limits sent with billing only', { access: 'billing_only', refund_limits: { max_amounts: { usd: 2000 }, max_payment_age_days: 7,
                                                                                   max_refunds: 1, refund_period_days: 30 } }]
    ].each do |name, params|
      it "rejects #{name} with a 422 and saves nothing" do
        save_access(params)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(hook.reload.settings).not_to have_key('captain')
      end
    end

    it 'refuses a stored entry with an unknown key or a key that is not an assistant ID' do
      [{ 'abc' => { 'access' => 'none' } }, { '1' => { 'access' => 'none', 'extra' => true } }, { '1' => 'none' }, ['none']].each do |entries|
        hook.settings = { 'captain' => { 'enabled' => true, 'assistants' => entries } }

        expect(hook).not_to be_valid
      end
    end
  end
end
