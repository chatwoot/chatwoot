namespace :licensing do # rubocop:disable Metrics/BlockLength
  desc 'Print this installation\'s id and environment fingerprint (send them to your vendor to get a license)'
  task installation_id: :environment do
    puts "installation_id: #{Licensing::Installation.installation_id}"
    Licensing::Installation::Fingerprint.current.each { |k, v| puts "#{k}: #{v.presence || '(unavailable)'}" }
  end

  desc 'Install a signed license file: rake licensing:install[/path/to/license.lic]'
  task :install, [:path] => :environment do |_t, args|
    abort 'usage: rake licensing:install[/path/to/license.lic]' if args[:path].blank?

    status = Licensing::Installation.install!(File.read(args[:path]), source: 'rake')
    puts "installed: #{status.license_id} customer=#{status.customer} state=#{status.state} expires_at=#{status.expires_at&.iso8601}"
  rescue Licensing::Installation::Token::Invalid => e
    abort "license rejected: #{e.message}"
  end

  desc 'Show license state, usage and audit-chain integrity'
  task status: :environment do
    abort 'licensing is not enabled in this build' unless Licensing::Installation.enabled?

    puts JSON.pretty_generate(Licensing::Installation.refresh_status!.to_h)
    puts JSON.pretty_generate(usage: Licensing::Installation.usage)
    broken = InstallationLicenseEvent.verify_chain
    puts broken ? "AUDIT CHAIN BROKEN at event #{broken}" : 'audit chain: ok'
  end

  desc 'Vendor-only: create a tenant: rake licensing:create_account[name,subdomain,admin_email,admin_name,password]'
  task :create_account, [:name, :subdomain, :admin_email, :admin_name, :password] => :environment do |_t, args|
    if args[:name].blank? || args[:subdomain].blank? || args[:admin_email].blank?
      abort 'usage: rake licensing:create_account[name,subdomain,admin_email,admin_name,password]'
    end

    password = args[:password].presence || "#{SecureRandom.alphanumeric(14)}aA1!"
    Licensing::Installation.provision do
      _user, account = AccountBuilder.new(
        account_name: args[:name], subdomain: args[:subdomain], user_full_name: args[:admin_name].presence || args[:name],
        email: args[:admin_email], user_password: password, confirmed: true
      ).perform
      InstallationLicenseEvent.record!('account_provisioned', license_id: Licensing::Installation.status.license_id,
                                                              data: { account_id: account.id, name: account.name })
      puts "account ##{account.id} created for #{args[:admin_email]}"
      puts "initial password: #{password}" if args[:password].blank?
    end
  end
end
