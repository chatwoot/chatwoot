require 'rails_helper'

describe SecretKeyBaseValidator do
  describe '.placeholder?' do
    it 'detects each placeholder value' do
      described_class::PLACEHOLDERS.each do |placeholder|
        expect(described_class.placeholder?(placeholder)).to be(true)
      end
    end

    it 'detects a placeholder wrapped in quotes or whitespace' do
      expect(described_class.placeholder?(" \"replace_with_lengthy_secure_hex\"\n")).to be(true)
    end

    it 'detects the docker-compose placeholder' do
      expect(described_class.placeholder?('__SECRET_KEY_BASE_PLACEHOLDER__')).to be(true)
    end

    it 'accepts a generated value' do
      expect(described_class.placeholder?(SecureRandom.hex(64))).to be(false)
    end

    it 'accepts a short random value' do
      expect(described_class.placeholder?(SecureRandom.alphanumeric(32))).to be(false)
    end
  end

  describe 'secret_key_base initializer' do
    let(:initializer) { Rails.root.join('config/initializers/secret_key_base.rb') }

    before do
      allow(Rails.application).to receive(:secret_key_base).and_return('replace_with_lengthy_secure_hex')
      allow(Rails.env).to receive(:local?).and_return(false)
      allow(described_class).to receive(:warn)
    end

    it 'boots with a placeholder outside development and test' do
      expect { load initializer }.not_to raise_error
    end
  end
end
