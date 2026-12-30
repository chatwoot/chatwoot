require 'rails_helper'

RSpec.describe DeviceVerification do
  describe '.enabled?' do
    before do
      GlobalConfig.clear_cache
    end

    it 'is true with the config enabled' do
      create(:installation_config, name: 'DEVICE_VERIFICATION_ENABLED', value: true)
      expect(described_class.enabled?).to be true
    end

    it 'is false with the config disabled' do
      create(:installation_config, name: 'DEVICE_VERIFICATION_ENABLED', value: false)
      expect(described_class.enabled?).to be false
    end

    it 'is false with no config row (default off)' do
      expect(described_class.enabled?).to be false
    end
  end
end
