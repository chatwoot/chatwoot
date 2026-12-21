require 'rails_helper'
require Rails.root.join('db/migrate/20261221213830_apply_netvy_account_defaults.rb')

RSpec.describe ApplyNetvyAccountDefaults do
  let(:disabled_features) { %w[captain_integration companies campaigns help_center] }
  let!(:account) { create(:account) }

  def run_migration
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }
  end

  before do
    InstallationConfig.find_or_initialize_by(name: 'INSTALLATION_NAME').update!(value: 'Chatwoot')
    InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').update!(
      value: [
        { 'name' => 'companies', 'enabled' => true },
        { 'name' => 'campaigns', 'enabled' => true },
        { 'name' => 'macros', 'enabled' => true }
      ]
    )
    account.enable_features(*disabled_features, 'macros', 'canned_responses')
    account.save!
  end

  it 'sets the installation name so the dashboard honors account feature flags' do
    run_migration

    expect(InstallationConfig.find_by(name: 'INSTALLATION_NAME').value).to eq('Netvy')
    expect(GlobalConfig.get_value('INSTALLATION_NAME')).to eq('Netvy')
  end

  it 'disables the unused modules on existing accounts and keeps the rest enabled' do
    run_migration

    account.reload
    disabled_features.each { |feature| expect(account.feature_enabled?(feature)).to be(false) }
    expect(account.feature_enabled?('macros')).to be(true)
    expect(account.feature_enabled?('canned_responses')).to be(true)
  end

  it 'makes new accounts start without the unused modules' do
    run_migration

    defaults = InstallationConfig.find_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').value
    expect(defaults.select { |feature| disabled_features.include?(feature['name']) }.pluck('enabled')).to eq([false] * 4)
    expect(defaults.find { |feature| feature['name'] == 'macros' }['enabled']).to be(true)

    new_account = create(:account)
    disabled_features.each { |feature| expect(new_account.feature_enabled?(feature)).to be(false) }
    expect(new_account.feature_enabled?('macros')).to be(true)
  end
end
