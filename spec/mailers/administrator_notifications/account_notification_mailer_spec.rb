require 'rails_helper'

RSpec.describe AdministratorNotifications::AccountNotificationMailer do
  let(:account) { create(:account, name: 'Test Account') }
  let(:mailer) { described_class.with(account: account) }
  let(:class_instance) { described_class.new }

  before do
    allow(described_class).to receive(:new).and_return(class_instance)
    allow(class_instance).to receive(:smtp_config_set_or_development?).and_return(true)
    account.custom_attributes['marked_for_deletion_at'] = 7.days.from_now.iso8601
    account.save!
  end

  describe '#account_deletion_user_initiated' do
    it 'sets the correct subject for user-initiated deletion' do
      mail = mailer.account_deletion_user_initiated(account, 'manual_deletion')
      expect(mail.subject).to eq('Your Chatwoot account deletion has been scheduled')
    end
  end

  describe '#account_deletion_for_inactivity' do
    it 'sets the correct subject for system-initiated deletion' do
      mail = mailer.account_deletion_for_inactivity(account, 'Account Inactive')
      expect(mail.subject).to eq('Your Chatwoot account is scheduled for deletion due to inactivity')
    end
  end

  describe '#trial_ending' do
    let(:notice) do
      {
        'account_name' => 'Acme <Support>', 'trial_end' => Time.utc(2026, 12, 24, 12).to_i, 'has_card' => false, 'cancelled' => false,
        'plan_name' => 'Business', 'free_plan_name' => 'Hacker'
      }
    end

    it 'tells an account without a card to add one before the trial ends' do
      mail = mailer.trial_ending(notice)
      body = mail.html_part&.decoded || mail.body.decoded

      expect(mail.subject).to eq('Your Chatwoot free trial ends on December 24, 2026')
      expect(body).to include('<strong>Acme &lt;Support&gt;</strong> ends on <strong>December 24, 2026</strong>')
      expect(body).to include('To keep Business, add a card before then.', 'Add a card')
    end

    it 'tells an account with a card when the first payment is charged' do
      body = mailer.trial_ending(notice.merge('has_card' => true)).body.decoded

      expect(body).to include('Your <strong>Business</strong> plan starts that day', 'Review your plan or cancel')
    end

    it 'tells a cancelled trial that it moves to the free plan' do
      body = mailer.trial_ending(notice.merge('has_card' => true, 'cancelled' => true)).body.decoded

      expect(body).to include('moves to the free Hacker plan when it ends', 'Review your billing')
      expect(body).not_to include('Review your plan or cancel')
    end
  end

  describe '#format_deletion_date' do
    it 'formats a valid date string' do
      date_str = '2024-12-31T12:00:00Z'
      formatted = described_class.new.send(:format_deletion_date, date_str)
      expect(formatted).to eq('December 31, 2024')
    end

    it 'handles blank dates' do
      formatted = described_class.new.send(:format_deletion_date, nil)
      expect(formatted).to eq('Unknown')
    end

    it 'handles invalid dates' do
      formatted = described_class.new.send(:format_deletion_date, 'invalid-date')
      expect(formatted).to eq('Unknown')
    end
  end
end
