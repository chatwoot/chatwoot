# Perfex CRM is connected per account (Settings → Integrations → Perfex CRM). These tasks move the
# old installation-wide settings into the account that owns that CRM, then report and clean the
# Perfex customers/contacts the old sync copied into every other account.
#
#   bundle exec rake "perfex:migrate_global_config[ACCOUNT_ID]"
#   bundle exec rake perfex:leaked_data                  # report only, writes a CSV under tmp/
#   bundle exec rake perfex:cleanup_leaked_data APPLY=1  # changes data; ACCOUNT_IDS=2,3 limits it
# rubocop:disable Metrics/BlockLength
namespace :perfex do
  desc 'Move the installation-wide Perfex settings (EXTERNAL_TICKET_*) into one account'
  task :migrate_global_config, [:account_id] => :environment do |_task, args|
    account = Account.find(args.fetch(:account_id))
    legacy_keys = {
      'system_url' => 'EXTERNAL_TICKET_SYSTEM_URL',
      'api_key' => 'EXTERNAL_TICKET_SYSTEM_API_KEY',
      'department_id' => 'EXTERNAL_TICKET_DEPARTMENT_ID'
    }
    settings = legacy_keys.transform_values { |key| GlobalConfigService.load(key, nil).to_s.strip }.compact_blank
    abort 'No legacy Perfex URL and API key found (EXTERNAL_TICKET_SYSTEM_URL / EXTERNAL_TICKET_SYSTEM_API_KEY).' unless
      settings.key?('system_url') && settings.key?('api_key')

    account.enable_features!(Crm::Perfex::Config::FEATURE_FLAG)
    account.hooks.find_or_initialize_by(app_id: Crm::Perfex::Config::APP_ID).update!(settings: settings, status: 'enabled')

    InstallationConfig.where(name: legacy_keys.values).destroy_all
    GlobalConfig.clear_cache
    %w[crm:perfex:directory:v1 crm:perfex:customer-directory:v1 crm:perfex:directory-sync:lock].each { |key| Redis::Alfred.delete(key) }

    puts "Perfex CRM #{settings['system_url']} is now connected to account #{account.id} (#{account.name}); a full sync was queued."
    puts 'Remove EXTERNAL_TICKET_* from the environment if they are still set there.'
  end

  desc 'Report Perfex customers/contacts copied into accounts that did not connect that CRM (read-only)'
  task leaked_data: :environment do
    path = Rails.root.join("tmp/perfex_leaked_data_#{Time.current.strftime('%Y%m%d%H%M%S')}.csv")
    Crm::Perfex::LeakedDataCleanupService.run(csv_path: path, only_ids: ENV['ACCOUNT_IDS'].to_s.split(',').compact_blank)
    puts "Dry run, nothing changed. Rows written to #{path}"
  end

  desc 'Remove Perfex data copied into accounts that did not connect that CRM (needs APPLY=1)'
  task cleanup_leaked_data: :environment do
    abort 'Pass APPLY=1 to change data, or run perfex:leaked_data for the report.' unless ENV['APPLY'] == '1'
    abort 'No account has a Perfex connection yet; run perfex:migrate_global_config first.' unless
      Integrations::Hook.exists?(app_id: Crm::Perfex::Config::APP_ID)

    path = Rails.root.join("tmp/perfex_cleaned_data_#{Time.current.strftime('%Y%m%d%H%M%S')}.csv")
    Crm::Perfex::LeakedDataCleanupService.run(csv_path: path, apply: true, only_ids: ENV['ACCOUNT_IDS'].to_s.split(',').compact_blank)
    puts "Cleaned. Rows written to #{path}"
  end
end
# rubocop:enable Metrics/BlockLength
