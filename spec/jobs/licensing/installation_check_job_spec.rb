require 'rails_helper'

RSpec.describe Licensing::InstallationCheckJob, :installation_license do
  it 'does nothing when licensing is not enabled' do
    expect { described_class.perform_now }.not_to change(InstallationLicenseEvent, :count)
  end

  it 'records a state transition in the audit log' do
    enable_installation_licensing!
    Licensing::Installation.install!(sign_license)
    Licensing::Installation.refresh_status!
    allow(Licensing::Installation).to receive(:refresh_status!).and_wrap_original do |original|
      InstallationState.instance.update!(license_token: nil)
      original.call
    end

    expect { described_class.perform_now }.to change { InstallationLicenseEvent.where(event_type: 'state_changed').count }.by(1)
    expect(InstallationLicenseEvent.last.data).to include('from' => 'active', 'to' => 'missing')
  end

  it 'runs even when the installation is unlicensed (licensing jobs are exempt from the job gate)' do
    enable_installation_licensing!
    expect(Licensing::Installation).not_to be_operational
    expect(described_class.perform_now).not_to be(false)
  end

  it 'lets other jobs run only while the installation is operational' do
    enable_installation_licensing!
    expect(Notification::RemoveOldNotificationJob.perform_now).to be(false)

    Licensing::Installation.install!(sign_license)
    expect(Notification::RemoveOldNotificationJob.perform_now).not_to be(false)
  end
end
