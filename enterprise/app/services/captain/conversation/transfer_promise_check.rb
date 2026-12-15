class Captain::Conversation::TransferPromiseCheck
  FEATURE = 'captain_transfer_promise_check'.freeze
  MODE_CONFIG = 'CAPTAIN_TRANSFER_PROMISE_CHECK_MODE'.freeze
  OFF = 'off'.freeze
  SHADOW = 'shadow'.freeze
  HANDOFF = 'handoff'.freeze
  THRESHOLD = 0.5
  CONTEXT_MESSAGES = 6
  CHARACTER_LIMIT = 2000
  TIMEOUT = 2
  QUESTION = {
    type: 'noul',
    instructions: 'Does `reply` tell the customer that a human agent is taking over or will reply in this conversation? ' \
                  '`conversation.messages` is the conversation before the reply, ending with the customer\'s latest message.',
    criteria: {
      'true' => 'The reply states, without any condition, that the customer is being transferred, connected, or handed over, ' \
                'or is about to be, to a human agent or team who will continue this conversation; or that a person or teammate ' \
                'will join, reply, or confirm something in this conversation, now or later. A reply that is only such a statement ' \
                'counts, even when it does not name a person.',
      'false' => 'The reply only offers a human agent or asks whether the customer wants one; says it will hand over only if ' \
                 'something happens later or after the customer sends more information; tells the customer to contact a person or ' \
                 'team somewhere else; describes what another team, provider, or process will do; says it forwarded or will forward ' \
                 'information without handing over the conversation; or does not mention a human taking over.'
    }
  }.freeze

  pattr_initialize [:conversation!, :reply!, :agent_name]

  def self.mode
    return OFF if Captain::JevClient.api_key.blank?

    GlobalConfigService.load(MODE_CONFIG, OFF)
  end

  def promised?
    probability = ask
    promised = probability >= THRESHOLD
    log_promise(probability) if promised
    promised
  rescue Captain::JevClient::HTTPError, Faraday::Error, JSON::ParserError, ArgumentError, TypeError => e
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
    false
  end

  private

  def ask
    body = Captain::JevClient.request_body(model: Captain::JevClient::DEFAULT_MODEL, state: state, questions: { transfer: QUESTION })
    response = Captain::JevClient.new(account_id: conversation.account_id, conversation_id: conversation.display_id, feature: FEATURE,
                                      timeout: TIMEOUT, shared_quota: false).call(body: body)
    answer = response.dig('answers', 'transfer', 'noul') if response.is_a?(Hash)
    probability = Float(answer, exception: false)
    raise ArgumentError, "Jev returned no probability between 0 and 1: #{answer.inspect}" unless probability&.between?(0, 1)

    probability
  end

  def state
    { conversation: { messages: earlier_messages }, reply: reply }
  end

  def earlier_messages
    conversation.messages
                .where(message_type: Captain::ConversationTranscript::MESSAGE_TYPES, private: false)
                .reorder(id: :desc)
                .limit(CONTEXT_MESSAGES)
                .filter_map { |message| Captain::ConversationTranscript.entry(message, CHARACTER_LIMIT) }
                .reverse
  end

  def log_promise(probability)
    Rails.logger.info({
      event: 'captain_transfer_promise_detected', mode: self.class.mode, account_id: conversation.account_id,
      conversation_id: conversation.id, conversation_display_id: conversation.display_id, probability: probability,
      agent_name: agent_name
    }.to_json)
  end
end
