class Captain::CannedResponseSuggestionService
  MODEL = Captain::JevClient::DEFAULT_MODEL
  FEATURE = 'canned_response_suggestion'.freeze
  MAX_SUGGESTIONS = 3
  THRESHOLD = 0.5
  MESSAGE_LIMIT = 5
  MESSAGE_CHARACTER_LIMIT = 2_000
  MAX_CANDIDATES = 50
  CONTENT_CHARACTER_LIMIT = 160
  QUESTION = 'Would sending `canned_response` as the next reply from the agent answer what the customer needs in `conversation.messages`?'.freeze
  CRITERIA = {
    'true' => 'The saved reply directly addresses what the customer most recently asked for or reported.',
    'false' => 'The saved reply is about something else, is only loosely related, or would fit almost any conversation.'
  }.freeze

  pattr_initialize [:account!, :conversation!, :user!]

  def perform
    return [] if messages.empty? || candidates.empty?

    suggestions = rank(ask)
    log_result(suggestions)
    suggestions.map { |suggestion| suggestion.slice(:id, :short_code) }
  rescue Captain::JevClient::HTTPError, Faraday::Error, JSON::ParserError => e
    Rails.logger.error("[CannedResponseSuggestion] account=#{account.id} conversation=#{conversation.display_id} failed: #{e.class.name}")
    ChatwootExceptionTracker.new(e, account: account).capture_exception
    []
  end

  private

  def rank(answers)
    candidates.each_with_index
              .map { |canned_response, index| suggestion(canned_response, answers[index.to_s]) }
              .select { |suggestion| suggestion[:probability] >= THRESHOLD }
              .max_by(MAX_SUGGESTIONS) { |suggestion| suggestion[:probability] }
  end

  def suggestion(canned_response, answer)
    probability = answer.is_a?(Hash) ? answer['noul'] : nil
    { id: canned_response.id, short_code: canned_response.short_code, probability: probability.is_a?(Numeric) ? probability : 0 }
  end

  def ask
    state = { conversation: { messages: messages } }
    questions = candidates.each_with_index.to_h { |canned_response, index| [index.to_s, question(canned_response)] }
    body = Captain::JevClient.request_body(model: MODEL, state: state, questions: questions)
    response = Captain::JevClient.new(account_id: account.id, conversation_id: conversation.display_id, feature: FEATURE).call(body: body)
    answers = response['answers'] if response.is_a?(Hash)
    answers.is_a?(Hash) ? answers : {}
  end

  def question(canned_response)
    {
      type: 'noul',
      instructions: {
        canned_response: {
          short_code: canned_response.short_code,
          content: canned_response.content.squish[0, CONTENT_CHARACTER_LIMIT]
        },
        question: QUESTION
      },
      criteria: CRITERIA
    }
  end

  def messages
    @messages ||= Captain::ConversationTranscript.new(conversation: conversation).messages.last(MESSAGE_LIMIT).map do |message|
      message.merge(text: message[:text][0, MESSAGE_CHARACTER_LIMIT])
    end
  end

  def candidates
    @candidates ||= account.canned_responses.visible_to(user).order(visibility: :desc, updated_at: :desc).limit(MAX_CANDIDATES).to_a
  end

  def log_result(suggestions)
    Rails.logger.info(
      "[CannedResponseSuggestion] account=#{account.id} conversation=#{conversation.display_id} " \
      "candidates=#{candidates.size} suggested=#{suggestions.pluck(:short_code).join(',')}"
    )
  end
end
