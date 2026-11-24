require 'rails_helper'

describe SecretKeyBaseValidator do
  describe '.validate!' do
    it 'raises for each placeholder value' do
      described_class::PLACEHOLDERS.each do |placeholder|
        expect { described_class.validate!(placeholder) }.to raise_error(ArgumentError, /bundle exec rails secret/)
      end
    end

    it 'raises for a placeholder wrapped in quotes or whitespace' do
      expect { described_class.validate!(" \"replace_with_lengthy_secure_hex\"\n") }.to raise_error(ArgumentError)
    end

    it 'accepts a generated value' do
      expect { described_class.validate!(SecureRandom.hex(64)) }.not_to raise_error
    end

    it 'accepts a short random value' do
      expect { described_class.validate!(SecureRandom.alphanumeric(32)) }.not_to raise_error
    end
  end

  describe 'secret_key_base initializer' do
    let(:initializer) { Rails.root.join('config/initializers/secret_key_base.rb') }

    before { allow(Rails.application).to receive(:secret_key_base).and_return('replace_with_lengthy_secure_hex') }

    it 'refuses to boot outside development and test' do
      allow(Rails.env).to receive(:local?).and_return(false)

      expect { load initializer }.to raise_error(ArgumentError, /SECRET_KEY_BASE/)
    end

    it 'boots in development and test' do
      expect { load initializer }.not_to raise_error
    end
  end
end
