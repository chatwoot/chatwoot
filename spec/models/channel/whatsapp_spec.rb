# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/reauthorizable_shared.rb'

RSpec.describe Channel::Whatsapp do
  describe '#serializable_hash' do
    it 'does not expose the business management token' do
      channel = build(:channel_whatsapp, business_management_token: 'business-token')

      expect(channel.serializable_hash).not_to have_key('business_management_token')
    end
  end

  describe '#template_access_token' do
    let(:channel) do
      build(
        :channel_whatsapp,
        provider: 'whatsapp_cloud',
        provider_config: { 'api_key' => 'api-key', 'source' => source },
        business_management_token: business_management_token
      )
    end
    let(:source) { 'embedded_signup' }

    context 'when running on Chatwoot Cloud' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true) }

      context 'with a business management token' do
        let(:business_management_token) { 'business-token' }

        it 'uses the business management token' do
          expect(channel.template_access_token).to eq('business-token')
        end
      end

      context 'without a business management token' do
        let(:business_management_token) { nil }

        it 'uses the provider API key' do
          expect(channel.template_access_token).to eq('api-key')
        end
      end

      context 'with a manually configured inbox' do
        let(:business_management_token) { 'business-token' }
        let(:source) { nil }

        it 'ignores the business management token' do
          expect(channel.template_access_token).to eq('api-key')
        end
      end
    end

    context 'when running outside Chatwoot Cloud' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false) }

      let(:business_management_token) { 'business-token' }

      it 'ignores the business management token' do
        expect(channel.template_access_token).to eq('api-key')
      end
    end
  end

  describe 'concerns' do
    let(:channel) { create(:channel_whatsapp) }

    before do
      stub_request(:post, 'https://waba.360dialog.io/v1/configs/webhook')
      stub_request(:get, 'https://waba.360dialog.io/v1/configs/templates')
    end

    it_behaves_like 'reauthorizable'

    context 'when prompt_reauthorization!' do
      it 'calls channel notifier mail for whatsapp' do
        admin_mailer = double
        mailer_double = double

        expect(AdministratorNotifications::ChannelNotificationsMailer).to receive(:with).and_return(admin_mailer)
        expect(admin_mailer).to receive(:whatsapp_disconnect).with(channel.inbox).and_return(mailer_double)
        expect(mailer_double).to receive(:deliver_later)

        channel.prompt_reauthorization!
      end
    end
  end

  describe 'validate_provider_config' do
    let(:channel) do
      build(:channel_whatsapp, provider: 'whatsapp_cloud', account: create(:account),
                               provider_config: { 'api_key' => 'test_key', 'phone_number_id' => 'random_id', 'app_secret' => 'test_secret' })
    end

    it 'validates false when provider config is wrong' do
      stub_request(:get, 'https://graph.facebook.com/v14.0//message_templates?access_token=test_key').to_return(status: 401)
      expect(channel.save).to be(false)
    end

    it 'validates true when provider config is right' do
      stub_request(:get, 'https://graph.facebook.com/v14.0//message_templates?access_token=test_key')
        .to_return(status: 200,
                   body: { data: [{
                     id: '123456789', name: 'test_template'
                   }] }.to_json)
      stub_request(:get, 'https://graph.facebook.com/v14.0//phone_numbers?fields=id&limit=100&access_token=test_key')
        .to_return(status: 200, body: { data: [{ id: 'random_id' }] }.to_json, headers: { 'Content-Type' => 'application/json' })
      stub_request(:get, 'https://graph.facebook.com/v14.0//message_templates')
        .with(headers: { 'Authorization' => 'Bearer test_key' })
        .to_return(status: 200, body: { data: [] }.to_json, headers: { 'Content-Type' => 'application/json' })
      expect(channel.save).to be(true)
    end

    it 'validates false when phone number id is wrong' do
      stub_request(:get, 'https://graph.facebook.com/v14.0//message_templates?access_token=test_key')
        .to_return(status: 200, body: { data: [] }.to_json)
      stub_request(:get, 'https://graph.facebook.com/v14.0//phone_numbers?fields=id&limit=100&access_token=test_key')
        .to_return(status: 200, body: { data: [{ id: 'another_phone_id' }] }.to_json, headers: { 'Content-Type' => 'application/json' })
      expect(channel.save).to be(false)
    end
  end

  describe '#record_webhook_messaging_account' do
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

    it 'records an account that differs from the stored business account' do
      channel.record_webhook_messaging_account('987654321')

      expect(channel.reload.provider_config).to include('business_account_id' => '123456789', 'webhook_messaging_account_id' => '987654321')
    end

    it 'ignores the stored business account' do
      channel.record_webhook_messaging_account('123456789')

      expect(channel.reload.provider_config).not_to have_key('webhook_messaging_account_id')
    end

    it 'does not save again for an account it already recorded' do
      channel.record_webhook_messaging_account('987654321')

      expect { channel.record_webhook_messaging_account('987654321') }.not_to(change { channel.reload.updated_at })
    end
  end

  describe '#adopt_webhook_messaging_account!' do
    let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

    before { channel.record_webhook_messaging_account('987654321') }

    it 'makes the recorded webhook account the business account' do
      expect(channel.adopt_webhook_messaging_account!('987654321', replacing: '123456789')).to be(true)

      expect(channel.reload.provider_config['business_account_id']).to eq('987654321')
      expect(channel.provider_config).not_to have_key('webhook_messaging_account_id')
    end

    it 'drops the templates of the previous account' do
      channel.update!(message_templates: [{ 'name' => 'old_template' }])

      channel.adopt_webhook_messaging_account!('987654321', replacing: '123456789')

      expect(channel.reload.message_templates).to eq({})
    end

    it 'keeps config changes saved after the channel was loaded' do
      stale_channel = described_class.find(channel.id)
      channel.provider_config['api_key'] = 'rotated_key'
      channel.save!(validate: false)

      stale_channel.adopt_webhook_messaging_account!('987654321', replacing: '123456789')

      expect(channel.reload.provider_config).to include('api_key' => 'rotated_key', 'business_account_id' => '987654321')
    end

    it 'does not switch when the recorded account changed since it was checked' do
      expect(channel.adopt_webhook_messaging_account!('111111111', replacing: '123456789')).to be(false)

      expect(channel.reload.provider_config['business_account_id']).to eq('123456789')
    end

    it 'does not switch when the business account changed since its templates failed' do
      channel.provider_config['business_account_id'] = '555555555'
      channel.save!(validate: false)

      expect(channel.adopt_webhook_messaging_account!('987654321', replacing: '123456789')).to be(false)

      expect(channel.reload.provider_config['business_account_id']).to eq('555555555')
    end
  end

  describe 'app secret' do
    let(:account) { create(:account) }
    let(:manual_config) { { 'api_key' => 'test_key', 'phone_number_id' => '123456789', 'source' => 'manual_setup_v2' } }

    def build_manual_channel(provider_config)
      build(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', provider_config: provider_config).tap do |channel|
        allow(channel).to receive(:validate_provider_config)
        allow(channel).to receive(:sync_templates)
      end
    end

    it 'is required to create a manual whatsapp cloud channel' do
      channel = build_manual_channel(manual_config)

      expect(channel).not_to be_valid
      expect(channel.errors[:provider_config]).to include('App secret is required')
    end

    it 'creates a manual whatsapp cloud channel with an app secret' do
      expect(build_manual_channel(manual_config.merge('app_secret' => 'secret'))).to be_valid
    end

    it 'is not required for embedded signup channels' do
      expect(build_manual_channel(manual_config.merge('source' => 'embedded_signup'))).to be_valid
    end

    context 'with an existing manual channel without an app secret' do
      let(:channel) do
        build_manual_channel(manual_config).tap { |channel| channel.save!(validate: false) }
      end

      it 'is pending app secret setup' do
        expect(channel.app_secret_pending?).to be(true)
      end

      it 'still allows updates without an app secret' do
        channel.provider_config = channel.provider_config.merge('api_key' => 'new_key')

        expect(channel).to be_valid
      end

      it 'is no longer pending once an app secret is added' do
        channel.update!(provider_config: channel.provider_config.merge('app_secret' => 'secret'))

        expect(channel.app_secret_pending?).to be(false)
      end
    end

    it 'cannot be removed once configured' do
      channel = build_manual_channel(manual_config.merge('app_secret' => 'secret'))
      channel.save!
      channel.provider_config = channel.provider_config.except('app_secret')

      expect(channel).not_to be_valid
    end

    it 'is required when a 360dialog channel switches to whatsapp cloud' do
      channel = build(:channel_whatsapp, account: account, provider: 'default').tap do |dialog_channel|
        allow(dialog_channel).to receive(:validate_provider_config)
        allow(dialog_channel).to receive(:sync_templates)
      end
      channel.save!
      channel.assign_attributes(provider: 'whatsapp_cloud', provider_config: manual_config)

      expect(channel).not_to be_valid
      expect(channel.errors[:provider_config]).to include('App secret is required')
    end

    it 'is required when an embedded signup channel moves to manual setup' do
      channel = build_manual_channel(manual_config.merge('source' => 'embedded_signup'))
      channel.save!
      channel.provider_config = channel.provider_config.merge('source' => 'manual_setup_v2')

      expect(channel).not_to be_valid
    end
  end

  describe 'webhook_verify_token' do
    before do
      # Stub webhook setup to prevent HTTP calls during channel creation
      setup_service = instance_double(Whatsapp::WebhookSetupService)
      allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
      allow(setup_service).to receive(:perform)
    end

    it 'generates webhook_verify_token if not present' do
      channel = create(:channel_whatsapp,
                       provider_config: {
                         'webhook_verify_token' => nil,
                         'api_key' => 'test_key',
                         'business_account_id' => '123456789'
                       },
                       provider: 'whatsapp_cloud',
                       account: create(:account),
                       validate_provider_config: false,
                       sync_templates: false)

      expect(channel.provider_config['webhook_verify_token']).not_to be_nil
    end

    it 'does not generate webhook_verify_token if present' do
      channel = create(:channel_whatsapp,
                       provider: 'whatsapp_cloud',
                       provider_config: {
                         'webhook_verify_token' => '123',
                         'api_key' => 'test_key',
                         'business_account_id' => '123456789'
                       },
                       account: create(:account),
                       validate_provider_config: false,
                       sync_templates: false)

      expect(channel.provider_config['webhook_verify_token']).to eq '123'
    end
  end

  describe 'webhook_token' do
    let(:webhook_url) { 'https://waba.360dialog.io/v1/configs/webhook' }
    let(:channel) do
      existing = create(:channel_whatsapp, provider: 'default', sync_templates: false, validate_provider_config: false)
      existing.update_column(:provider_config, existing.provider_config.except('webhook_token')) # rubocop:disable Rails/SkipsModelValidations
      described_class.find(existing.id)
    end

    it 'registers the webhook url with a new webhook token on save' do
      stub_request(:post, webhook_url)

      channel.update!(message_templates: [])

      token = channel.reload.provider_config['webhook_token']
      expect(token).to be_present
      expect(a_request(:post, webhook_url).with { |req| JSON.parse(req.body)['url'].end_with?("?webhook_token=#{token}") }).to have_been_made
    end

    it 'registers the same webhook token from overlapping saves' do
      registered_urls = []
      stub_request(:post, webhook_url).with { |req| registered_urls << JSON.parse(req.body)['url'] }
      stale_channel = described_class.find(channel.id)

      channel.update!(message_templates: [])
      stale_channel.update!(message_templates: [])

      token = channel.reload.provider_config['webhook_token']
      expect(registered_urls.map { |url| url.split('?webhook_token=').last }).to eq([token, token])
    end

    it 'does not store the webhook token when the webhook url is not accepted' do
      stub_request(:post, webhook_url).to_return(status: 401)

      expect(channel.update(message_templates: [])).to be(false)
      expect(channel.reload.provider_config['webhook_token']).to be_nil
    end

    it 'does not register the webhook url when the channel is invalid' do
      stub_request(:post, webhook_url)
      duplicate = described_class.new(account: channel.account, provider: 'default', phone_number: channel.phone_number,
                                      provider_config: { 'api_key' => 'test_key' })

      expect(duplicate.save).to be(false)
      expect(a_request(:post, webhook_url)).not_to have_been_made
    end

    it 'keeps an existing webhook token' do
      stub_request(:post, webhook_url)
      channel.update!(provider_config: channel.provider_config.merge('webhook_token' => 'existing-token'))

      channel.update!(message_templates: [])

      expect(channel.reload.provider_config['webhook_token']).to eq('existing-token')
    end
  end

  describe 'webhook setup after creation' do
    let(:account) { create(:account) }
    let(:webhook_service) { instance_double(Whatsapp::WebhookSetupService) }

    before do
      allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(webhook_service)
      allow(webhook_service).to receive(:perform)
    end

    context 'when channel is created through embedded signup' do
      it 'does not raise error if webhook setup fails' do
        allow(webhook_service).to receive(:perform).and_raise(StandardError, 'Webhook error')

        expect do
          create(:channel_whatsapp,
                 account: account,
                 provider: 'whatsapp_cloud',
                 provider_config: {
                   'source' => 'embedded_signup',
                   'business_account_id' => 'test_waba_id',
                   'api_key' => 'test_access_token'
                 },
                 validate_provider_config: false,
                 sync_templates: false)
        end.not_to raise_error
      end
    end

    context 'when channel is created through manual setup' do
      it 'setups webhooks via after_commit callback' do
        expect(Whatsapp::WebhookSetupService).to receive(:new).and_return(webhook_service)
        expect(webhook_service).to receive(:perform)

        # Explicitly set source to nil to test manual setup behavior (not embedded_signup)
        create(:channel_whatsapp,
               account: account,
               provider: 'whatsapp_cloud',
               provider_config: {
                 'business_account_id' => 'test_waba_id',
                 'api_key' => 'test_access_token',
                 'app_secret' => 'test_app_secret',
                 'source' => nil
               },
               validate_provider_config: false,
               sync_templates: false)
      end
    end

    context 'when channel is created with different provider' do
      it 'does not setup webhooks for 360dialog provider' do
        expect(Whatsapp::WebhookSetupService).not_to receive(:new)

        create(:channel_whatsapp,
               account: account,
               provider: 'default',
               provider_config: {
                 'source' => 'embedded_signup',
                 'api_key' => 'test_360dialog_key'
               },
               validate_provider_config: false,
               sync_templates: false)
      end
    end
  end

  describe '#teardown_webhooks' do
    let(:account) { create(:account) }

    context 'when channel is whatsapp_cloud with embedded_signup' do
      it 'calls WebhookTeardownService on destroy' do
        # Mock the setup service to prevent HTTP calls during creation
        setup_service = instance_double(Whatsapp::WebhookSetupService)
        allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
        allow(setup_service).to receive(:perform)

        channel = create(:channel_whatsapp,
                         account: account,
                         provider: 'whatsapp_cloud',
                         provider_config: {
                           'source' => 'embedded_signup',
                           'business_account_id' => 'test_waba_id',
                           'api_key' => 'test_access_token',
                           'phone_number_id' => '123456789'
                         },
                         validate_provider_config: false,
                         sync_templates: false)

        teardown_service = instance_double(Whatsapp::WebhookTeardownService)
        allow(Whatsapp::WebhookTeardownService).to receive(:new).with(channel).and_return(teardown_service)
        allow(teardown_service).to receive(:perform)

        channel.destroy

        expect(Whatsapp::WebhookTeardownService).to have_received(:new).with(channel)
        expect(teardown_service).to have_received(:perform)
      end
    end

    context 'when channel is not embedded_signup' do
      it 'calls WebhookTeardownService on destroy' do
        # Mock the setup service to prevent HTTP calls during creation
        setup_service = instance_double(Whatsapp::WebhookSetupService)
        allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
        allow(setup_service).to receive(:perform)

        channel = create(:channel_whatsapp,
                         account: account,
                         provider: 'whatsapp_cloud',
                         provider_config: {
                           'business_account_id' => 'test_waba_id',
                           'api_key' => 'test_access_token'
                         },
                         validate_provider_config: false,
                         sync_templates: false)

        teardown_service = instance_double(Whatsapp::WebhookTeardownService)
        allow(Whatsapp::WebhookTeardownService).to receive(:new).with(channel).and_return(teardown_service)
        allow(teardown_service).to receive(:perform)

        channel.destroy

        expect(teardown_service).to have_received(:perform)
      end
    end
  end

  describe '#voice_enabled?' do
    let(:account) { create(:account) }

    before { account.enable_features!('channel_voice') }

    it 'returns true for embedded-signup whatsapp_cloud channels with calling_enabled' do
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud',
                                          validate_provider_config: false, sync_templates: false)
      channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'calling_enabled' => true))

      expect(channel.voice_enabled?).to be true
    end

    it 'returns true for manual whatsapp_cloud channels with calling_enabled' do
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud',
                                          validate_provider_config: false, sync_templates: false)
      channel.update!(provider_config: channel.provider_config.merge('source' => 'manual', 'app_secret' => 'secret', 'calling_enabled' => true))

      expect(channel.voice_enabled?).to be true
    end

    it 'returns false for default-provider channels (360dialog) even with calling_enabled' do
      channel = create(:channel_whatsapp, account: account, provider: 'default',
                                          validate_provider_config: false, sync_templates: false)
      channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'calling_enabled' => true))

      expect(channel.voice_enabled?).to be false
    end

    it 'returns false when the channel_voice feature is disabled on the account' do
      account.disable_features!('channel_voice')
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud',
                                          validate_provider_config: false, sync_templates: false)
      channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'calling_enabled' => true))

      expect(channel.voice_enabled?).to be false
    end
  end

  describe '#inbound_calls_enabled?' do
    let(:account) { create(:account) }

    it 'returns true by default when nothing has been toggled' do
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud',
                                          validate_provider_config: false, sync_templates: false)
      expect(channel.inbound_calls_enabled?).to be true
    end

    it 'returns false only when explicitly disabled in provider_config' do
      channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud',
                                          validate_provider_config: false, sync_templates: false)
      channel.update!(provider_config: channel.provider_config.merge('inbound_calls_enabled' => false))

      expect(channel.inbound_calls_enabled?).to be false
    end
  end

  describe '#message_templates' do
    let(:templates_data) { [{ 'name' => 'order_confirmation', 'status' => 'APPROVED' }] }
    let(:channel) { create(:channel_whatsapp, sync_templates: false, validate_provider_config: false, message_templates: templates_data) }

    it 'does not load message_templates on default find' do
      loaded_channel = described_class.find(channel.id)
      expect(loaded_channel.has_attribute?(:message_templates)).to be(false)
    end

    it 'lazy-loads message_templates on access' do
      loaded_channel = described_class.find(channel.id)
      expect(loaded_channel.message_templates).to eq(templates_data)
      expect(loaded_channel.has_attribute?(:message_templates)).to be(true)
    end

    it 'caches message_templates after first access' do
      loaded_channel = described_class.find(channel.id)
      loaded_channel.message_templates

      expect(described_class).not_to receive(:unscoped)
      expect(loaded_channel.message_templates).to eq(templates_data)
    end

    it 'allows updating message_templates' do
      loaded_channel = described_class.find(channel.id)
      allow(loaded_channel).to receive(:validate_provider_config)
      new_templates = [{ 'name' => 'shipping_confirmation' }]

      loaded_channel.update!(message_templates: new_templates)

      expect(loaded_channel.reload.message_templates).to eq(new_templates)
    end

    it 'returns default attribute value for new records without querying database' do
      new_channel = described_class.new
      expect(described_class).not_to receive(:unscoped)
      expect(new_channel.message_templates).to eq({})
    end

    it 'supports count queries without error' do
      create(:channel_whatsapp, sync_templates: false, validate_provider_config: false)
      expect { described_class.count }.not_to raise_error
      expect(described_class.count).to be >= 1
    end

    it 'preserves custom projection in count query' do
      create(:channel_whatsapp, phone_number: '+15555550111', sync_templates: false, validate_provider_config: false)
      expect(described_class.reselect(:phone_number).count).to be >= 1
    end

    it 'preserves predicate blocks in count query' do
      create(:channel_whatsapp, phone_number: '+15555550111', provider: 'default', sync_templates: false, validate_provider_config: false)
      expect(described_class.count { |c| c.provider == 'default' }).to be >= 1
    end

    it 'loads persisted templates before assigning new ones' do
      loaded_channel = described_class.find(channel.id)
      expect(loaded_channel.has_attribute?(:message_templates)).to be(false)

      loaded_channel.message_templates = templates_data
      expect(loaded_channel.message_templates_changed?).to be(false)
    end
  end
end
