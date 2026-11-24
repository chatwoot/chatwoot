require 'rails_helper'

describe ApplicationMailer do
  it 'delivers later through a job that does not log arguments' do
    expect(described_class.delivery_job.log_arguments?).to be(false)
    expect(Devise::Mailer.delivery_job.log_arguments?).to be(false)
  end
end
