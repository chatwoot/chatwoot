require 'rails_helper'

RSpec.describe PrefixedSecureToken do
  # Any table with a string column works. The signing key table has no foreign keys, so plain ids are enough.
  let(:model_class) do
    Class.new(ApplicationRecord) do
      self.table_name = 'contact_identity_signing_keys'

      def self.name
        'PrefixedSecureTokenRecord'
      end

      include PrefixedSecureToken

      prefixed_secure_token :secret, prefix: 'test_', length: 40
    end
  end

  def create_record(**attributes)
    model_class.create!(account_id: 1, inbox_id: 1, **attributes)
  end

  it 'does not set the token before the record is created' do
    expect(model_class.new.secret).to be_nil
  end

  it 'sets the prefix and a base58 random part of the given length on create' do
    record = create_record

    expect(record.secret).to match(/\Atest_[1-9A-HJ-NP-Za-km-z]{40}\z/)
    expect(record.reload.secret).to start_with('test_')
  end

  it 'gives each record a different token' do
    expect(create_record.secret).not_to eq create_record.secret
  end

  it 'keeps a token that is set before create' do
    expect(create_record(secret: 'test_given').secret).to eq 'test_given'
  end

  it 'does not change the token when the record is updated' do
    record = create_record

    expect { record.update!(updated_at: 1.day.from_now) }.not_to change(record, :secret)
  end
end
