require 'rails_helper'

# Runs random orders of key creates, key deletes and feature toggles on two inboxes.
# After each step it checks the stored keys, which tokens verify, and the secret format.
# Replay one seed with PROPERTY_SEED=<seed>.
RSpec.describe 'Signing keys across creates, deletes and feature toggles', type: :model do
  replay_seed = ENV.fetch('PROPERTY_SEED', nil)
  seeds = replay_seed ? [replay_seed.to_i] : (1..30).to_a

  # The alphabet of SecureRandom.base58, which generate_unique_secure_token uses.
  secret_format = /\Acw_sk_[1-9A-HJ-NP-Za-km-z]{64}\z/

  let(:operation_count) { 20 }
  let(:account) { create(:account) }
  let(:widgets) { create_list(:channel_widget, 2, account: account) }
  let(:inbox_ids) { widgets.map { |widget| widget.inbox.id } }
  # For each inbox id, the secrets it holds now, in the order they were created.
  let(:live_secrets) { inbox_ids.index_with { [] } }
  # Every secret ever created, with the id of its inbox.
  let(:created_secrets) { [] }
  let(:feature_on) { { value: true } }
  let(:operations) { [] }

  before { account.enable_features!(ContactIdentity::SigningKey::FEATURE) }

  def failure_message(seed, detail)
    "Seed #{seed} failed after #{operations.size} operations: #{detail}\n  #{operations.join("\n  ")}"
  end

  def random_create(random)
    inbox_id = inbox_ids.sample(random: random)
    operations << "create a key on inbox #{inbox_id} (model holds #{live_secrets[inbox_id].size})"

    key = Inbox.find(inbox_id).contact_identity_signing_keys.create
    if live_secrets[inbox_id].size < ContactIdentity::SigningKey::MAX_KEYS_PER_INBOX
      record_created_key(inbox_id, key)
    else
      check_refused_key(key)
    end
  end

  def record_created_key(inbox_id, key)
    raise "create failed: #{key.errors.full_messages.join(', ')}" unless key.persisted?

    live_secrets[inbox_id] << key.secret
    created_secrets << { secret: key.secret, inbox_id: inbox_id }
  end

  def check_refused_key(key)
    raise 'a third key was saved' if key.persisted?
    return if key.errors.full_messages == ['An inbox can have at most 2 signing keys']

    raise "unexpected errors: #{key.errors.full_messages.join(', ')}"
  end

  def random_delete(random)
    inbox_id, secret = live_secrets.flat_map { |id, secrets| secrets.map { |value| [id, value] } }.sample(random: random)
    return operations << 'delete skipped: no live key' if inbox_id.nil?

    operations << "delete the key ending #{secret.last(4)} on inbox #{inbox_id}"
    ContactIdentity::SigningKey.where(inbox_id: inbox_id).find { |key| key.secret == secret }.destroy!
    live_secrets[inbox_id].delete(secret)
  end

  def random_toggle(_random)
    feature_on[:value] = !feature_on[:value]
    operations << "turn the feature #{feature_on[:value] ? 'on' : 'off'}"

    if feature_on[:value]
      account.enable_features!(ContactIdentity::SigningKey::FEATURE)
    else
      account.disable_features!(ContactIdentity::SigningKey::FEATURE)
    end
  end

  def run_random_operation(random)
    send("random_#{%w[create create delete toggle].sample(random: random)}", random)
  end

  # Loads the channel again for each check, as each widget request does, so a feature toggle is read from the database.
  def token_verifies?(inbox_id, secret)
    channel = Inbox.find(inbox_id).channel
    params = { identity_token: JWT.encode({ identifier: 'user-1' }, secret, 'HS256') }
    ContactIdentity::Verifier.new(channel: channel, identifier: nil, params: params, strategies: [ContactIdentity::Strategies::JwtStrategy])
                             .perform.verified?
  end

  def check_stored_keys(seed)
    inbox_ids.each do |inbox_id|
      stored = ContactIdentity::SigningKey.where(inbox_id: inbox_id).order(:id).map(&:secret)
      expect(stored).to eq(live_secrets[inbox_id]), failure_message(seed, "inbox #{inbox_id} holds other keys than the model")
      expect(stored.size).to be <= ContactIdentity::SigningKey::MAX_KEYS_PER_INBOX, failure_message(seed, "inbox #{inbox_id} holds too many keys")
    end
  end

  def check_tokens(seed)
    created_secrets.each do |created|
      inbox_ids.each do |inbox_id|
        expected = feature_on[:value] && live_secrets[inbox_id].include?(created[:secret])
        detail = "a token from the key ending #{created[:secret].last(4)} of inbox #{created[:inbox_id]} " \
                 "should #{expected ? '' : 'not '}verify on inbox #{inbox_id}"
        expect(token_verifies?(inbox_id, created[:secret])).to eq(expected), failure_message(seed, detail)
      end
    end
  end

  def check_secrets(seed, secret_format)
    secrets = created_secrets.pluck(:secret)
    expect(secrets).to all(match(secret_format)), failure_message(seed, 'a secret does not match the format')
    expect(secrets.uniq.size).to eq(secrets.size), failure_message(seed, 'two secrets are the same')
  end

  def expect_key_rules_to_hold(seed, secret_format)
    random = Random.new(seed)
    operation_count.times do
      begin
        run_random_operation(random)
      rescue StandardError => e
        raise failure_message(seed, "#{e.class}: #{e.message}")
      end
      check_stored_keys(seed)
      check_tokens(seed)
      check_secrets(seed, secret_format)
    end
  end

  seeds.each do |seed|
    it "keeps the key rules for seed #{seed}" do
      expect_key_rules_to_hold(seed, secret_format)
    end
  end
end
