require 'rails_helper'

RSpec.describe ContactIdentity::SigningKey do
  let(:inbox) { create(:inbox) }

  it 'generates a prefixed secret with a random part long enough for HS256 when it is created' do
    signing_key = described_class.create!(inbox: inbox)

    expect(signing_key.secret).to start_with('cw_sk_')
    expect(signing_key.secret.delete_prefix('cw_sk_')).to match(/\A[[:alnum:]]{64}\z/)
  end

  it 'gives each key a different secret' do
    first_key, second_key = create_list(:contact_identity_signing_key, 2, inbox: inbox)

    expect(first_key.secret).not_to eq second_key.secret
  end

  it 'takes its account from its inbox' do
    signing_key = described_class.create!(inbox: inbox, account: create(:account))

    expect(signing_key.reload.account_id).to eq inbox.account_id
  end

  it 'allows a key on an API inbox' do
    expect(described_class.new(inbox: create(:channel_api).inbox)).to be_valid
  end

  it 'does not allow a key on an inbox that cannot receive a signed token' do
    signing_key = described_class.new(inbox: create(:inbox, :with_email))

    expect(signing_key).not_to be_valid
    expect(signing_key.errors[:inbox]).to include('must be a website or API inbox')
  end

  it 'allows two keys for an inbox' do
    described_class.create!(inbox: inbox)

    expect(described_class.new(inbox: inbox)).to be_valid
  end

  it 'does not allow a third key for an inbox' do
    create_list(:contact_identity_signing_key, 2, inbox: inbox)
    signing_key = described_class.new(inbox: inbox)

    expect(signing_key).not_to be_valid
    expect(signing_key.errors[:base]).to include('An inbox can have at most 2 signing keys')
  end

  it 'counts only the keys of its own inbox' do
    create_list(:contact_identity_signing_key, 2, inbox: create(:inbox))

    expect(described_class.new(inbox: inbox)).to be_valid
  end

  it 'locks the inbox before it counts the keys, so a second create waits for the first' do
    queries = []
    collect = ->(*, payload) { queries << payload[:sql] }

    ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') { described_class.create!(inbox: inbox) }

    lock = queries.index { |sql| sql.include?('FROM "inboxes"') && sql.include?('FOR UPDATE') }
    count = queries.index { |sql| sql.include?('COUNT(') && sql.include?('"contact_identity_signing_keys"') }
    expect(lock).not_to be_nil
    expect(lock).to be < count
  end
end
