RSpec.shared_context 'with Shopify credential encryption' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('shopify-offline-token-test-key32')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
  end
end
