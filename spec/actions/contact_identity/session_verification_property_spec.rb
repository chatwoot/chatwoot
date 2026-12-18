require 'rails_helper'

# Runs random orders of sign-ins, identifier edits and merges, and checks the session verification rule after each step.
# Replay one seed with PROPERTY_SEED=<seed>.
RSpec.describe 'Session verification across sign-ins, identifier edits and merges', type: :model do
  replay_seed = ENV.fetch('PROPERTY_SEED', nil)
  seeds = replay_seed ? [replay_seed.to_i] : (1..30).to_a

  let(:operation_count) { 25 }
  let(:browser_count) { 4 }
  # Token identifiers and agent edits share one pool, so an edit can bring back a value an old mark vouched for.
  let(:identifiers) { %w[user-1 user-2 user-3] }
  let(:emails) { [nil, 'one@example.com', 'two@example.com'] }

  let(:account) { create(:account) }
  let(:web_widget) { create(:channel_widget, account: account) }
  let(:inbox) { web_widget.inbox }

  # The ids of the session each browser uses now. A sign-in as another identifier gives the browser a new session.
  let(:browsers) { Array.new(browser_count) { web_widget.create_contact_inbox.id } }
  # For each session id, the last identifier the session proved with a token.
  let(:proved) { {} }
  let(:operations) { [] }
  # The session of the token sign-in in the current step, if the step was one.
  let(:current_step) { {} }

  def failure_message(seed, detail)
    "Seed #{seed} failed after #{operations.size} operations: #{detail}\n  #{operations.join("\n  ")}"
  end

  def contacts
    Contact.where(account: account).order(:id).to_a
  end

  def free_identifiers
    identifiers - Contact.where(account: account).where.not(identifier: nil).pluck(:identifier)
  end

  # The widget moves the browser to a new contact when it signs in as another identifier. See ContactsController#set_user.
  def session_for_identifier(index, identifier)
    session = ContactInbox.find(browsers[index])
    return session unless session.contact.identifier.present? && session.contact.identifier != identifier

    new_session = web_widget.create_contact_inbox
    browsers[index] = new_session.id
    new_session
  end

  # Follows set_user with a valid hash: the flag is set first, then the visitor details are written.
  def random_hmac_sign_in(random)
    index = random.rand(browser_count)
    identifier = identifiers.sample(random: random)
    operations << "hmac sign-in: browser #{index} as #{identifier}"

    session = session_for_identifier(index, identifier)
    session.update!(hmac_verified: true)
    ContactIdentifyAction.new(contact: session.contact, params: { identifier: identifier }, contact_inbox: session,
                              discard_invalid_attrs: true).perform
  end

  # Follows the identify endpoint with a valid token.
  def random_token_sign_in(random)
    index = random.rand(browser_count)
    identifier = identifiers.sample(random: random)
    email = emails.sample(random: random)
    operations << "token sign-in: browser #{index} as #{identifier} with email #{email.inspect}"

    session = session_for_identifier(index, identifier)
    ContactIdentity::VerifiedIdentifyAction.new(contact_inbox: session, source: 'jwt', identifier: identifier, email: email).perform
    proved[session.id] = identifier
    current_step[:token_session_id] = session.id
  end

  def random_identifier_edit(random)
    contact = contacts.sample(random: random)
    identifier = (free_identifiers + [nil]).sample(random: random)
    operations << "agent edit: contact #{contact.id} identifier #{contact.identifier.inspect} to #{identifier.inspect}"

    contact.update!(identifier: identifier)
  end

  def random_merge(random)
    base, mergee = contacts.sample(2, random: random)
    return operations << 'merge skipped: only one contact' if mergee.nil?

    operations << "merge: contact #{mergee.id} (#{mergee.identifier.inspect}) into contact #{base.id} (#{base.identifier.inspect})"
    ContactMergeAction.new(account: account, base_contact: base, mergee_contact: mergee).perform
  end

  def run_random_operation(random, with_tokens:)
    choices = with_tokens ? %w[hmac_sign_in token_sign_in token_sign_in identifier_edit merge] : %w[hmac_sign_in identifier_edit merge]
    send("random_#{choices.sample(random: random)}", random)
  end

  def check_token_sign_in(seed)
    session_id = current_step[:token_session_id]
    return if session_id.nil?

    detail = "session #{session_id} is not verified after its token sign-in"
    expect(ContactInbox.find(session_id).verified?).to be(true), failure_message(seed, detail)
  end

  def check_token_rule(seed)
    check_token_sign_in(seed)
    contacts.each do |contact|
      sessions = ContactInbox.where(contact: contact).order(:id).to_a
      verified_sessions = sessions.select { |session| session.verified?(contact) }
      verified_for_ids = ContactInbox.verified_for(contact).order(:id).ids
      expect(verified_for_ids).to eq(verified_sessions.map(&:id)), failure_message(seed, "verified_for and verified? differ on contact #{contact.id}")
      verified_sessions.each { |session| check_verified_session(seed, session, contact) }
    end
  end

  def check_verified_session(seed, session, contact)
    expect(session.hmac_verified? || session.verified_identifier.present?).to be(true),
                                                                              failure_message(seed, "session #{session.id} is verified with no proof")
    return unless contact.identity_verified?

    expect(proved[session.id]).to eq(contact.identifier),
                                  failure_message(seed, "session #{session.id} is verified but proved #{proved[session.id].inspect}, " \
                                                        "contact #{contact.id} is #{contact.identifier.inspect}")
  end

  def check_hmac_rule(seed)
    ContactInbox.where(inbox: inbox).find_each do |session|
      expect(session.verified?).to eq(session.hmac_verified?), failure_message(seed, "session #{session.id} verified? differs from hmac_verified")
      expect(session.verified_identifier).to be_nil, failure_message(seed, "session #{session.id} has a verified_identifier")
    end
  end

  def expect_rule_to_hold(seed, with_tokens:)
    random = Random.new(seed)
    browsers
    operation_count.times do
      current_step.clear
      begin
        run_random_operation(random, with_tokens: with_tokens)
      rescue StandardError => e
        raise failure_message(seed, "#{e.class}: #{e.message}")
      end
      with_tokens ? check_token_rule(seed) : check_hmac_rule(seed)
    end
  end

  context 'with token sign-ins' do
    seeds.each do |seed|
      it "keeps the rule for seed #{seed}" do
        expect_rule_to_hold(seed, with_tokens: true)
      end
    end
  end

  context 'without token sign-ins' do
    seeds.each do |seed|
      it "keeps HMAC behaviour for seed #{seed}" do
        expect_rule_to_hold(seed, with_tokens: false)
      end
    end
  end
end
