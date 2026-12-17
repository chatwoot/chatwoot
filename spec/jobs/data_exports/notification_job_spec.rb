require 'rails_helper'

RSpec.describe DataExports::NotificationJob do
  around do |example|
    with_modified_env(FRONTEND_URL: 'https://app.example.com', SMTP_ADDRESS: 'smtp.example.com') { example.run }
  end

  before do
    allow(AdministratorNotifications::AccountNotificationMailer).to receive(:delivery_method).and_return(:test)
  end

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:record) { DataExports::CreationService.new(account: account, initiated_by: admin, options: {}).perform }

  it 'emails the operation page once after completion' do
    DataExports::ContactsJob.perform_now(record, record.active_run_id)
    expect do
      2.times { described_class.perform_now(record) }
    end.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(ActionMailer::Base.deliveries.last.body.encoded).to include("settings/data/exports/#{record.id}")
    expect(ActionMailer::Base.deliveries.last.body.decoded).to include('View your export')
    expect(record.reload.notification_sent_at).to be_present
  end

  it 'preserves account-customized contact export emails' do
    create(:email_template, account: account, name: 'contact_export_complete',
                            body: '<p>Custom contact export <a href="{{ action_url }}">Open</a></p>')
    DataExports::ContactsJob.perform_now(record, record.active_run_id)
    described_class.perform_now(record)
    expect(ActionMailer::Base.deliveries.last.body.decoded).to include('Custom contact export', "settings/data/exports/#{record.id}")
  end

  it 'delivers the conversation entry to its requester without a signed file URL' do
    export = account.data_exports.create!(initiated_by: admin, data_type: 'conversations', name: 'Conversations', status: :completed,
                                          completed_at: Time.current, export_options: { schema_version: 1 },
                                          export_file: { io: StringIO.new('body'), filename: 'conversations.csv' })
    expect { described_class.enqueue_pending }.to have_enqueued_job(described_class).with(export)
    2.times { described_class.perform_now(export) }
    email = ActionMailer::Base.deliveries.last
    expect(email.to).to eq([admin.email])
    expect(email.subject).to eq('Your conversation export is ready')
    links = Nokogiri::HTML(email.body.decoded).css('a').map { |link| link['href'] }
    expect(links).to include("https://app.example.com/app/accounts/#{account.id}/settings/data/exports/#{export.id}")
    expect(links.join).not_to include('/rails/active_storage', 'X-Amz-Signature')
  end

  it 'recovers a lost contact notification and records delivery only after SMTP is configured' do
    DataExports::ContactsJob.perform_now(record, record.active_run_id)
    clear_enqueued_jobs
    with_modified_env(SMTP_ADDRESS: nil) { described_class.perform_now(record) }
    expect(record.reload.notification_sent_at).to be_nil
    expect { described_class.enqueue_pending }.to have_enqueued_job(described_class).with(record)
    expect { perform_enqueued_jobs(only: described_class) }.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(record.reload.notification_sent_at).to be_present
  end

  it 'does not send a completion email to a removed requester' do
    DataExports::ContactsJob.perform_now(record, record.active_run_id)
    account.account_users.find_by!(user: admin).destroy!
    expect { described_class.perform_now(record) }.not_to(change { ActionMailer::Base.deliveries.size })
  end
end
