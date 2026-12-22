require 'rails_helper'
require 'rake'
require 'tempfile'

RSpec.describe 'licensing rake tasks', :installation_license do
  before(:all) do # rubocop:disable RSpec/BeforeAfterAll
    Rails.application.load_tasks unless Rake::Task.task_defined?('licensing:status')
  end

  before do
    enable_installation_licensing!
    allow(Account::SignUpEmailValidationService).to receive(:new).and_return(instance_double(Account::SignUpEmailValidationService, perform: true))
  end

  def run_task(name, *)
    task = Rake::Task[name]
    task.reenable
    task.invoke(*)
  end

  def license_file(token)
    Tempfile.create(['license', '.lic']) do |file|
      file.write(token)
      file.flush
      yield file.path
    end
  end

  it 'prints the installation id and the environment fingerprint' do
    expect { run_task('licensing:installation_id') }
      .to output(/installation_id: #{InstallationState.instance.installation_id}.*hostname:.*domain:/m).to_stdout
  end

  it 'installs a valid license file' do
    license_file(sign_license) do |path|
      expect { run_task('licensing:install', path) }.to output(/installed: lic_test customer=ACME state=active/).to_stdout
    end
  end

  it 'aborts on a forged license file and keeps the current state' do
    license_file(forge_license) do |path|
      expect { run_task('licensing:install', path) }.to raise_error(SystemExit).and output(/license rejected/).to_stderr
    end
    expect(Licensing::Installation.refresh_status!.state).to eq('missing')
  end

  it 'aborts without a path' do
    expect { run_task('licensing:install') }.to raise_error(SystemExit).and output(/usage/).to_stderr
  end

  it 'reports state, usage and audit-chain integrity' do
    Licensing::Installation.install!(sign_license)
    expect { run_task('licensing:status') }.to output(/"state": "active".*"accounts"=>0|"accounts": 0.*audit chain: ok/m).to_stdout
  end

  it 'detects a tampered audit log' do
    Licensing::Installation.install!(sign_license)
    InstallationLicenseEvent.update_all(data: { 'x' => 1 }) # rubocop:disable Rails/SkipsModelValidations
    expect { run_task('licensing:status') }.to output(/AUDIT CHAIN BROKEN/).to_stdout
  end

  describe 'licensing:create_account' do
    before { Licensing::Installation.install!(sign_license) }

    it 'creates a tenant with a subdomain, records it, and prints a generated password' do
      expect { run_task('licensing:create_account', 'Acme', 'acme.chat.test', 'admin@acme.test', 'Admin') }
        .to output(/created for admin@acme.test.*initial password:/m).to_stdout

      account = Account.find_by(subdomain: 'acme.chat.test')
      expect(account).to be_present
      expect(InstallationLicenseEvent.where(event_type: 'account_provisioned').last.data).to include('account_id' => account.id)
    end

    it 'stops at the accounts limit of the license' do
      Licensing::Installation.install!(sign_license('limits' => { 'accounts' => 1 }, 'issued_at' => 1.minute.from_now.iso8601))
      expect { run_task('licensing:create_account', 'One', 'one.chat.test', 'one@x.test') }.to output(/created/).to_stdout
      expect { run_task('licensing:create_account', 'Two', 'two.chat.test', 'two@x.test') }
        .to raise_error(CustomExceptions::License::QuotaExceeded)
    end

    it 'requires name, subdomain and admin email' do
      expect { run_task('licensing:create_account', 'NoSub') }.to raise_error(SystemExit).and output(/usage/).to_stderr
    end
  end
end
