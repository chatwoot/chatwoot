# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountUser, type: :model do
  describe 'associations' do
    # option and dependant nullify
    it { is_expected.to belong_to(:custom_role).optional }
  end

  describe 'notification settings' do
    it 'pushes missed calls by default' do
      account_user = create(:account_user)

      setting = account_user.user.notification_settings.find_by(account_id: account_user.account_id)
      expect(setting.push_voice_call_missed?).to be(true)
      expect(setting.push_conversation_assignment?).to be(true)
    end
  end

  describe 'custom role validation' do
    let(:account) { create(:account) }
    let(:account_user) { create(:account_user, account: account) }

    it 'allows a custom role from the same account' do
      account_user.custom_role = create(:custom_role, account: account)

      expect(account_user).to be_valid
    end

    it 'rejects a custom role from another account' do
      account_user.custom_role = create(:custom_role)

      expect(account_user).not_to be_valid
      expect(account_user.errors[:custom_role]).to be_present
    end

    it 'rejects moving a membership with a custom role to another account' do
      account_user.update!(custom_role: create(:custom_role, account: account))
      account_user.account = create(:account)

      expect(account_user).not_to be_valid
    end

    it 'rejects a custom role id that does not exist' do
      account_user.custom_role_id = 0

      expect(account_user).not_to be_valid
    end
  end

  describe 'permissions' do
    context 'when custom role is assigned' do
      it 'returns permissions of the custom role along with `custom_role` permission' do
        account = create(:account)
        custom_role = create(:custom_role, account: account)
        account_user = create(:account_user, account: account, custom_role: custom_role)

        expect(account_user.permissions).to eq(custom_role.permissions + ['custom_role'])
      end
    end

    context 'when custom role is not assigned' do
      it 'returns permissions of the default role' do
        account = create(:account)
        account_user = create(:account_user, account: account)

        expect(account_user.permissions).to eq([account_user.role])
      end
    end
  end

  describe 'filtered unread count invalidation' do
    it 'invalidates filtered counts when the custom role assignment changes' do
      account = create(:account)
      user = create(:user)
      account_user = create(:account_user, account: account, user: user)
      custom_role = create(:custom_role, account: account)
      invalidator = instance_double(Conversations::UnreadCounts::FilteredCountInvalidator, user_visibility_changed!: true)

      allow(Conversations::UnreadCounts::FilteredCountInvalidator).to receive(:new).and_return(invalidator)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      account_user.update!(custom_role_id: custom_role.id)

      expect(invalidator).to have_received(:user_visibility_changed!).with(user_id: user.id)
      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
        'account.cache_invalidated',
        kind_of(Time),
        account: account,
        cache_keys: account.cache_keys
      )
    end
  end

  describe 'audit log' do
    context 'when account user is created' do
      it 'has associated audit log created' do
        account_user = create(:account_user)
        account_user_audit_log = Audited::Audit.where(auditable_type: 'AccountUser', action: 'create').first
        expect(account_user_audit_log).to be_present
        expect(account_user_audit_log.associated).to eq(account_user.account)
      end
    end

    context 'when account user is updated' do
      it 'has associated audit log created' do
        account_user = create(:account_user)
        account_user.update!(availability: 'offline')
        account_user_audit_log = Audited::Audit.where(auditable_type: 'AccountUser', action: 'update').first
        expect(account_user_audit_log).to be_present
        expect(account_user_audit_log.associated).to eq(account_user.account)
        expect(account_user_audit_log.audited_changes).to eq('availability' => [0, 1])
      end
    end
  end

  describe 'cloud trial' do
    let(:account) { create(:account) }

    before do
      allow(Enterprise::Billing::TrialService).to receive(:enabled?).and_return(true)
      allow(Enterprise::CreateStripeCustomerJob).to receive(:perform_later)
    end

    it 'claims a trial and queues billing setup when the account gets its first administrator' do
      create(:user, account: account, role: :administrator)

      expect(account.reload.custom_attributes).to include('trial_pending' => true, 'is_creating_customer' => true)
      expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).with(account).once
    end

    it 'starts the trial when an agent of an account without administrators is promoted' do
      agent = create(:user, account: account, role: :agent)
      expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)

      agent.account_users.find_by(account: account).update!(role: :administrator)

      expect(account.reload.custom_attributes['trial_pending']).to be(true)
      expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).once
    end

    it 'starts one trial when two administrators are added together' do
      # Both rows commit before either callback runs, so each callback sees the other administrator.
      ActiveRecord::Base.transaction do
        create(:user, account: account, role: :administrator)
        create(:user, account: account, role: :administrator)
      end

      expect(account.reload.custom_attributes['trial_pending']).to be(true)
      expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).once
    end

    it 'does not start a trial for an account that already has an administrator' do
      create(:user, account: account, role: :administrator)
      account.update!(custom_attributes: {})

      create(:user, account: account, role: :administrator)

      expect(account.reload.custom_attributes).not_to have_key('trial_pending')
      expect(Enterprise::CreateStripeCustomerJob).to have_received(:perform_later).once
    end

    it 'does not start a trial for an account that already has a Stripe customer' do
      account.update!(custom_attributes: { 'stripe_customer_id' => 'cus_123' })

      create(:user, account: account, role: :administrator)

      expect(account.reload.custom_attributes).not_to have_key('trial_pending')
      expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
    end

    it 'leaves the trial to onboarding for a signup that has not picked its billing currency' do
      account.update!(custom_attributes: { 'onboarding_step' => 'account_details' })

      create(:user, account: account, role: :administrator)

      expect(account.reload.custom_attributes).not_to have_key('trial_pending')
      expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
    end

    context 'when the billing currency has to be picked' do
      let(:account) { create(:account, locale: 'pt_BR') }

      before { allow(Enterprise::Billing::Currencies).to receive(:enabled?).and_return(true) }

      it 'keeps the trial claim for the currency choice instead of setting up billing in the locale\'s currency' do
        create(:user, account: account, role: :administrator)

        expect(account.reload.custom_attributes['trial_pending']).to be(true)
        expect(account.custom_attributes).not_to have_key('is_creating_customer')
        expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
      end

      it 'starts the trial once the account has a billing currency' do
        account.update!(custom_attributes: { 'billing_currency' => 'usd' })

        create(:user, account: account, role: :administrator)

        expect(account.reload.custom_attributes['trial_pending']).to be(true)
      end
    end

    it 'does not start a trial when trials are turned off' do
      allow(Enterprise::Billing::TrialService).to receive(:enabled?).and_return(false)

      create(:user, account: account, role: :administrator)

      expect(account.reload.custom_attributes).not_to have_key('trial_pending')
      expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
    end

    it 'does not start a trial for a Shopify-billed account' do
      shopify_account = create(:account, billing_provider: 'shopify', signup_source: 'shopify')

      create(:user, account: shopify_account, role: :administrator)

      expect(shopify_account.reload.custom_attributes).not_to have_key('trial_pending')
      expect(Enterprise::CreateStripeCustomerJob).not_to have_received(:perform_later)
    end
  end
end
