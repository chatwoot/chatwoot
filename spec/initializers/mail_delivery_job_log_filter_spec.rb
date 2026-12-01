require 'rails_helper'

describe MailDeliveryJobLogFilter do
  let(:log_subscriber) { ActiveJob::LogSubscriber.new }
  let(:user) { create(:user) }

  def args_info(job)
    log_subscriber.send(:args_info, job)
  end

  def enqueued_job(&)
    job = nil
    ActiveSupport::Notifications.subscribed(->(event) { job = event.payload[:job] }, 'enqueue.active_job', &)
    job
  end

  it 'wraps a method the Active Job log subscriber still defines' do
    expect(ActiveJob::LogSubscriber.ancestors).to include(described_class)
    expect(ActiveJob::LogSubscriber.private_method_defined?(:args_info, false)).to be(true)
  end

  it 'logs the mailer, method and record of a Devise mail but not the token' do
    job = enqueued_job { user.send_confirmation_instructions }

    info = args_info(job)

    expect(job).to be_a(ActionMailer::MailDeliveryJob)
    expect(info).to start_with(' with arguments: "Devise::Mailer", "confirmation_instructions", "deliver_now", {')
    expect(info).to include(user.to_global_id.to_s, 'args: [', '"[FILTERED]"')
    expect(info).not_to include(user.confirmation_token)
  end

  it 'filters sensitive keys in mailer params and keeps the rest' do
    job = ActionMailer::MailDeliveryJob.new('AdministratorNotifications::ChannelNotificationsMailer', 'example', 'deliver_now',
                                            params: { account_id: 1, access_token: 'params-token',
                                                      redirect_url: 'https://example.com/?code=redirect-code' },
                                            args: [1])

    info = args_info(job)

    expect(info).to include('account_id: 1', 'access_token: "[FILTERED]"', 'redirect_url: "[FILTERED]"', 'args: [1]')
    expect(info).not_to include('params-token', 'redirect-code')
  end

  it 'does not change the job arguments' do
    job = enqueued_job { user.send_confirmation_instructions }

    args_info(job)

    expect(job.arguments.last[:args]).to include(user.confirmation_token)
  end

  it 'leaves other jobs untouched' do
    job = WebhookJob.new('https://example.com', { event: 'message_created' }, :account_webhook)

    expect(args_info(job)).to eq(' with arguments: "https://example.com", {event: "message_created"}, :account_webhook')
  end
end
