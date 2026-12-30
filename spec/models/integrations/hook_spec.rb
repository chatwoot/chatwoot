require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Integrations::Hook do
  it_behaves_like 'reauthorizable'

  context 'with validations' do
    it { is_expected.to validate_presence_of(:app_id) }
    it { is_expected.to validate_presence_of(:account_id) }
  end

  describe 'inbox ownership' do
    let(:account) { create(:account) }

    it 'rejects a nonexistent inbox ID' do
      missing_inbox_id = create(:inbox, account: account).id + 1
      record = build(:integrations_hook, :dialogflow, account: account, inbox_id: missing_inbox_id)

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include('must belong to the same account as the hook')
    end

    it 'allows an inbox belonging to the same account' do
      inbox = create(:inbox, account: account)
      record = build(:integrations_hook, :dialogflow, account: account, inbox: inbox)

      expect(record).to be_valid
    end

    it 'rejects an inbox belonging to another account' do
      record = build(:integrations_hook, :dialogflow, account: account, inbox: create(:inbox))

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include('must belong to the same account as the hook')
    end

    it 'rejects new disabled hooks with a foreign inbox' do
      record = build(:integrations_hook, :dialogflow, account: account, inbox: create(:inbox), status: :disabled)

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include('must belong to the same account as the hook')
    end

    it 'preserves account integrations without an inbox' do
      expect(build(:integrations_hook, account: account, inbox: nil)).to be_valid
    end

    it 'still requires an inbox for Dialogflow' do
      record = build(:integrations_hook, :dialogflow, account: account, inbox: nil)

      expect(record).not_to be_valid
      expect(record.errors[:inbox_id]).to include("can't be blank")
    end
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
  end

  describe 'when trying to create multiple hooks for an app' do
    let(:account) { create(:account) }

    context 'when app allows multiple hooks' do
      it 'allows to create succesfully' do
        create(:integrations_hook, account: account, app_id: 'webhook')
        expect(build(:integrations_hook, account: account, app_id: 'webhook').valid?).to be true
      end
    end

    context 'when app doesnot allow multiple hooks' do
      it 'throws invalid error' do
        create(:integrations_hook, account: account, app_id: 'slack')
        expect(build(:integrations_hook, account: account, app_id: 'slack').valid?).to be false
      end
    end
  end

  describe 'Shopify shop identity' do
    let(:account) { create(:account) }

    before do
      InstallationConfig.where(name: 'ENABLE_SHOPIFY_INTEGRATION').first_or_initialize.update!(value: true)
      account.enable_features!('shopify_integration')
    end

    it 'normalizes the shop domain before validation' do
      hook = create(:integrations_hook, :shopify, account: account, reference_id: 'My-Store.MyShopify.Com')

      expect(hook.reference_id).to eq('my-store.myshopify.com')
    end

    it 'rejects invalid shop domains' do
      hook = build(:integrations_hook, :shopify, account: account, reference_id: 'example.com')

      expect(hook).not_to be_valid
      expect(hook.errors[:reference_id]).to be_present
    end

    it 'enforces global case-insensitive shop uniqueness across accounts' do
      create(:integrations_hook, :shopify, account: account, reference_id: 'my-store.myshopify.com')
      second_account = create(:account)
      second_account.enable_features!('shopify_integration')

      duplicate_hook = build(
        :integrations_hook,
        :shopify,
        account: second_account,
        reference_id: 'MY-STORE.MYSHOPIFY.COM'
      )

      expect(duplicate_hook).not_to be_valid
      expect(duplicate_hook.errors[:reference_id]).to include('has already been taken')
    end
  end

  describe 'woocommerce hooks' do
    let(:account) { create(:account) }

    before { account.enable_features!('woocommerce_integration') }

    it 'normalizes the store URL into reference_id' do
      hook = create(
        :integrations_hook,
        :woocommerce,
        account: account,
        reference_id: 'https://buyshop.co.il/',
        settings: { 'name' => 'BuyShop', 'store_url' => 'https://buyshop.co.il/', 'consumer_key' => 'ck_key' }
      )

      expect(hook.reference_id).to eq('https://buyshop.co.il')
      expect(hook.settings['store_url']).to eq('https://buyshop.co.il')
    end

    it 'rejects a duplicate store URL on the same account' do
      create(:integrations_hook, :woocommerce, account: account, reference_id: 'https://buyshop.co.il')
      duplicate = build(:integrations_hook, :woocommerce, account: account, reference_id: 'https://buyshop.co.il')

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:reference_id]).to include('has already been taken')
    end

    it 'allows the same store URL on another account' do
      create(:integrations_hook, :woocommerce, account: account, reference_id: 'https://buyshop.co.il')
      other_account = create(:account)
      other_account.enable_features!('woocommerce_integration')
      other_hook = build(:integrations_hook, :woocommerce, account: other_account, reference_id: 'https://buyshop.co.il')

      expect(other_hook).to be_valid
    end
  end

  describe 'scopes' do
    let(:account) { create(:account) }
    let(:inbox) { create(:inbox, account: account) }
    let!(:account_hook) { create(:integrations_hook, account: account, app_id: 'webhook') }
    let!(:inbox_hook) do
      create(:integrations_hook, :dialogflow, account: account, inbox: inbox)
    end

    it 'returns account hooks' do
      expect(described_class.account_hooks.pluck(:id)).to include(account_hook.id)
      expect(described_class.account_hooks.pluck(:id)).not_to include(inbox_hook.id)
    end

    it 'returns inbox hooks' do
      expect(described_class.inbox_hooks.pluck(:id)).to include(inbox_hook.id)
      expect(described_class.inbox_hooks.pluck(:id)).not_to include(account_hook.id)
    end
  end

  describe '#crm_integration?' do
    let(:account) { create(:account) }

    before do
      account.enable_features('crm_integration')
    end

    it 'returns true for leadsquared integration' do
      hook = create(:integrations_hook,
                    account: account,
                    app_id: 'leadsquared',
                    settings: {
                      access_key: 'test',
                      secret_key: 'test',
                      endpoint_url: 'https://api.leadsquared.com'
                    })
      expect(hook.send(:crm_integration?)).to be true
    end

    it 'returns false for non-crm integrations' do
      hook = create(:integrations_hook, account: account, app_id: 'slack')
      expect(hook.send(:crm_integration?)).to be false
    end
  end

  describe '#trigger_setup_if_crm' do
    let(:account) { create(:account) }

    before do
      account.enable_features('crm_integration')
      allow(Crm::SetupJob).to receive(:perform_later)
    end

    context 'when integration is a CRM' do
      it 'enqueues setup job' do
        create(:integrations_hook,
               account: account,
               app_id: 'leadsquared',
               settings: {
                 access_key: 'test',
                 secret_key: 'test',
                 endpoint_url: 'https://api.leadsquared.com'
               })
        expect(Crm::SetupJob).to have_received(:perform_later)
      end
    end

    context 'when integration is not a CRM' do
      it 'does not enqueue setup job' do
        create(:integrations_hook, account: account, app_id: 'slack')
        expect(Crm::SetupJob).not_to have_received(:perform_later)
      end
    end
  end

  describe 'leadsquared endpoint url validation' do
    let(:account) { create(:account) }

    before do
      account.enable_features('crm_integration')
      allow(Crm::SetupJob).to receive(:perform_later)
    end

    def leadsquared_hook(endpoint_url)
      build(:integrations_hook, :leadsquared, account: account,
                                              settings: { 'access_key' => 'key', 'secret_key' => 'secret', 'endpoint_url' => endpoint_url })
    end

    it 'allows a LeadSquared API endpoint' do
      expect(leadsquared_hook('https://api-in21.leadsquared.com/v2/')).to be_valid
    end

    it 'allows a blank endpoint' do
      expect(build(:integrations_hook, :leadsquared, account: account, settings: { 'access_key' => 'key', 'secret_key' => 'secret' })).to be_valid
    end

    it 'rejects an endpoint outside LeadSquared' do
      hook = leadsquared_hook('https://example.com/v2/')

      expect(hook).not_to be_valid
      expect(hook.errors[:base]).to include(I18n.t('errors.leadsquared.invalid_endpoint_url'))
    end

    it 'rejects changing the endpoint of an existing hook to another host' do
      hook = leadsquared_hook('https://api.leadsquared.com/v2/')
      hook.save!

      expect(hook.update(settings: hook.settings.merge('endpoint_url' => 'http://10.0.0.1/v2/'))).to be(false)
      expect(hook.errors[:base]).to include(I18n.t('errors.leadsquared.invalid_endpoint_url'))
    end

    it 'does not block other updates when the endpoint is unchanged' do
      hook = leadsquared_hook('https://api.leadsquared.com/v2/')
      hook.save!
      hook.update_column(:settings, hook.settings.merge('endpoint_url' => 'https://example.com/v2/')) # rubocop:disable Rails/SkipsModelValidations

      expect(hook.update(settings: hook.settings.merge('enable_conversation_activity' => true))).to be(true)
    end
  end

  describe 'openai api key validation' do
    let(:account) { create(:account) }

    it 'prevents saving an openai hook with an invalid key' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(false)

      hook = build(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'sk-bad' })

      expect(hook).not_to be_valid
      expect(hook.errors[:base]).to include(I18n.t('errors.openai.invalid_api_key'))
    end

    it 'prevents saving an openai hook with a blank key' do
      hook = build(:integrations_hook, :openai, account: account, settings: { 'api_key' => '' })

      expect(hook).not_to be_valid
    end

    it 'allows saving an openai hook with a valid key' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)

      hook = build(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'sk-good' })

      expect(hook).to be_valid
    end

    it 'skips validation when an enabled openai hook is saved without changing the api key' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      hook = create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'sk-good' })

      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(false)

      expect(hook.save).to be true
    end

    it 'validates when a disabled openai hook is re-enabled' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      hook = create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'sk-bad' })
      hook.update!(status: :disabled)

      allow(Integrations::Openai::KeyValidator).to receive(:valid?).with('sk-bad').and_return(false)

      expect(hook.update(status: :enabled)).to be false
      expect(hook.errors[:base]).to include(I18n.t('errors.openai.invalid_api_key'))
    end

    it 'skips validation for disabled hooks' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
      hook = create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'sk-good' })

      # Even with validator returning false, disable succeeds because disabled hooks skip validation
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(false)
      hook.disable
      expect(hook.reload).to be_disabled
    end

    it 'does not validate keys for non-openai hooks' do
      allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(false)

      hook = build(:integrations_hook, account: account, app_id: 'slack')

      expect(hook).to be_valid
    end
  end

  describe 'google translate credential validation' do
    let!(:hook) do
      allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
      create(:integrations_hook, :google_translate)
    end

    it 'rejects a broken key saved on an existing hook' do
      allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(false)

      expect(hook.update(settings: { project_id: 'test', credentials: { 'private_key' => 'sample' } })).to be(false)
      expect(hook.errors[:base]).to include(I18n.t('errors.google_translate.invalid_credentials'))
    end

    it 'does not call Google when disabling a hook' do
      expect(Integrations::GoogleTranslate::CredentialsValidator).not_to receive(:valid?)

      hook.update!(status: :disabled)
    end

    it 'rejects enabling a hook with unsupported stored credentials' do
      allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_call_original
      hook.update!(status: :disabled)
      hook.update_columns(settings: hook.settings.merge('credentials' => {})) # rubocop:disable Rails/SkipsModelValidations

      expect(hook.update(status: :enabled)).to be(false)
      expect(hook.reload).to be_disabled
    end
  end

  describe 'cloudflare realtimekit credential validation' do
    let(:account) { create(:account) }
    let(:settings) { { 'account_id' => 'account_id', 'app_id' => 'app_id', 'api_token' => 'api_token' } }

    it 'prevents saving a RealtimeKit hook with an invalid API token' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :invalid_api_token))

      hook = build(:integrations_hook, :dyte, account: account, settings: settings)

      expect(hook).not_to be_valid
      expect(hook.errors[:base]).to include(I18n.t('errors.cloudflare.realtimekit.invalid_api_token'))
    end

    it 'prevents saving a RealtimeKit hook with an invalid account or missing token permissions' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :invalid_account_or_permissions))

      hook = build(:integrations_hook, :dyte, account: account, settings: settings)

      expect(hook).not_to be_valid
      expect(hook.errors[:base]).to include(I18n.t('errors.cloudflare.realtimekit.invalid_account_or_permissions'))
    end

    it 'prevents saving a RealtimeKit hook when the app is not found' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :app_not_found))

      hook = build(:integrations_hook, :dyte, account: account, settings: settings)

      expect(hook).not_to be_valid
      expect(hook.errors[:base]).to include(I18n.t('errors.cloudflare.realtimekit.app_not_found'))
    end

    it 'allows saving a RealtimeKit hook with valid credentials' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(true))

      hook = build(:integrations_hook, :dyte, account: account, settings: settings)

      expect(hook).to be_valid
    end

    it 'skips validation when an enabled RealtimeKit hook is saved without changing credentials' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(true))
      hook = create(:integrations_hook, :dyte, account: account, settings: settings)

      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :invalid_api_token))
      hook.settings['account_id'] = 'account_id'

      expect(hook.save).to be true
    end

    it 'validates when a disabled RealtimeKit hook is re-enabled' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(true))
      hook = create(:integrations_hook, :dyte, account: account, settings: settings)
      hook.update!(status: :disabled)

      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .with('account_id', 'app_id', 'api_token')
        .and_return(cloudflare_validator_result(false, :invalid_api_token))

      expect(hook.update(status: :enabled)).to be false
      expect(hook.errors[:base]).to include(I18n.t('errors.cloudflare.realtimekit.invalid_api_token'))
    end

    it 'skips validation for disabled RealtimeKit hooks' do
      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(true))
      hook = create(:integrations_hook, :dyte, account: account, settings: settings)

      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :invalid_api_token))
      hook.disable

      expect(hook.reload).to be_disabled
    end

    it 'allows disabling a persisted legacy Dyte hook without RealtimeKit credentials' do
      hook = build(:integrations_hook, :dyte, account: account, settings: { 'organization_id' => 'org_id', 'api_key' => 'dyte_api_key' })
      hook.save!(validate: false)

      allow(Integrations::Cloudflare::RealtimeKitCredentialsValidator).to receive(:validate)
        .and_return(cloudflare_validator_result(false, :invalid_api_token))

      expect(hook.disable).to be true
      expect(hook.reload).to be_disabled
    end

    it 'allows re-enabling a persisted legacy Dyte hook without RealtimeKit credential validation' do
      hook = build(:integrations_hook, :dyte, account: account, settings: { 'organization_id' => 'org_id', 'api_key' => 'dyte_api_key' })
      hook.save!(validate: false)
      hook.disable

      expect(Integrations::Cloudflare::RealtimeKitCredentialsValidator).not_to receive(:validate)

      expect(hook.update(status: :enabled)).to be true
      expect(hook.reload).to be_enabled
    end

    it 'validates settings when a legacy Dyte hook settings payload is changed' do
      hook = build(:integrations_hook, :dyte, account: account, settings: { 'organization_id' => 'org_id', 'api_key' => 'dyte_api_key' })
      hook.save!(validate: false)

      hook.settings = { 'account_id' => 'account_id' }

      expect(hook).not_to be_valid
      expect(hook.errors[:settings]).to include(': Invalid settings data')
    end

    it 'rejects new legacy Dyte hooks' do
      hook = build(:integrations_hook, :dyte,
                   account: account,
                   status: :disabled,
                   settings: { 'organization_id' => 'org_id', 'api_key' => 'dyte_api_key' })

      expect(hook).not_to be_valid
      expect(hook.errors[:settings]).to include(': Invalid settings data')
    end
  end

  def cloudflare_validator_result(success, error = nil)
    Integrations::Cloudflare::RealtimeKitCredentialsValidator::Result.new(success, error)
  end
end
