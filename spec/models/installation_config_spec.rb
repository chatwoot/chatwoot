# frozen_string_literal: true

require 'rails_helper'

RSpec.describe InstallationConfig do
  subject(:installation_config) { described_class.new(name: 'INSTALLATION_NAME') }

  it { is_expected.to validate_presence_of(:name) }

  it 'rejects an unsupported Instagram login method' do
    config = described_class.new(name: 'INSTAGRAM_LOGIN_METHOD', value: 'facebook_login')
    expect(config).not_to be_valid
    expect(config.errors[:value]).to be_present
  end

  it 'accepts only environment names that Langfuse supports' do
    ['', 'staging', 'production-eu_2', 'a' * 40].each do |value|
      expect(described_class.new(name: 'LANGFUSE_ENVIRONMENT', value: value)).to be_valid
    end

    ['Production', 'pre prod', 'langfuse-staging', "staging\n", 'a' * 41].each do |value|
      expect(described_class.new(name: 'LANGFUSE_ENVIRONMENT', value: value)).not_to be_valid
    end
  end

  describe 'global config cache' do
    let(:config_name) { 'CACHE_TEST_CONFIG' }
    let(:config) { create(:installation_config, name: config_name, value: 'original') }

    before { GlobalConfig.clear_cache }

    it 'replaces a cached miss when a setting is created' do
      expect(GlobalConfig.get_value(config_name)).to be_nil

      config

      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'invalidates a value change after commit even when a later save only updates the lock' do
      expect(GlobalConfig.get_value(config.name)).to eq('original')

      described_class.transaction do
        config.update!(value: 'updated')
        config.update!(locked: false)

        expect(GlobalConfig.get_value(config_name)).to eq('original')
      end

      expect(GlobalConfig.get_value(config_name)).to eq('updated')
    end

    it 'keeps the cached value when only the lock changes' do
      GlobalConfig.get_value(config.name)

      config.update!(locked: false)

      expect(described_class).not_to receive(:find_by)
      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'keeps the cached value when a change is rolled back' do
      GlobalConfig.get_value(config.name)

      described_class.transaction do
        config.update!(value: 'updated')
        raise ActiveRecord::Rollback
      end

      expect(described_class).not_to receive(:find_by)
      expect(GlobalConfig.get_value(config_name)).to eq('original')
    end

    it 'invalidates the previous and new cache entries when a setting is renamed' do
      new_name = 'RENAMED_CACHE_TEST_CONFIG'
      GlobalConfig.get(config.name, new_name)

      config.update!(name: new_name)

      expect(GlobalConfig.get_value(config_name)).to be_nil
      expect(GlobalConfig.get_value(new_name)).to eq('original')
    end

    it 'invalidates the persisted name when a setting with an unsaved name change is deleted' do
      GlobalConfig.get_value(config.name)

      config.name = 'UNSAVED_CACHE_TEST_CONFIG'
      config.destroy!

      expect(GlobalConfig.get_value(config_name)).to be_nil
    end
  end

  describe 'new record defaults' do
    it 'initializes serialized_value with indifferent access' do
      expect(installation_config.serialized_value).to eq({}.with_indifferent_access)
    end

    it 'returns nil for value before assignment' do
      expect(installation_config.value).to be_nil
    end
  end
end
