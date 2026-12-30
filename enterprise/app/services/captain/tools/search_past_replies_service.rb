class Captain::Tools::SearchPastRepliesService < RubyLLM::Tool
  prepend Captain::Tools::Instrumentation
  include Captain::Copilot::ConversationAccess

  MAX_SEARCHES = 3
  MAX_RESULTS = 5
  CANDIDATE_LIMIT = 25
  MAX_INDEX_PAGES = 4
  QUERY_LENGTH = (3..200)
  TEXT_LIMIT = 1_000
  SOURCES = %i[index database].freeze
  INDEX_FALLBACK_ERRORS = [Faraday::Error, Searchkick::Error, OpenSearch::Transport::Transport::Error].freeze
  MIN_WORD_LENGTH = 3
  MAX_DATABASE_WORDS = 4

  description 'Search replies that agents of this business sent to customers in other conversations'
  parameter :query, description: 'Words describing the customer question to look for in past agent replies', required: true

  def self.candidate_message_ids(query, where:, offset: 0)
    Message.search(query, fields: %w[content], where: where, operator: 'or',
                          limit: CANDIDATE_LIMIT, offset: offset, load: false).map { |hit| hit.id.to_i }
  end

  def initialize(account:, user:, conversation:, source: :index, fallback_to_database: false)
    raise ArgumentError, "Unknown past reply source: #{source}" unless SOURCES.include?(source)

    @account = account
    @user = user
    @conversation = conversation
    @source = source
    @fallback_to_database = fallback_to_database
    @last_source = source
    @searches = 0
    super()
  end

  def name
    'search_past_replies'
  end

  def execute(query: nil, **)
    return 'The query must be text between 3 and 200 characters.' unless query.is_a?(String) && QUERY_LENGTH.cover?(query.strip.length)
    return 'The search limit for this draft has been reached.' if @searches >= MAX_SEARCHES

    @searches += 1
    replies = past_replies(query.strip)
    log_search(replies.size)
    return 'No past replies found for the given query' if replies.empty?

    replies.map { |reply| format_reply(reply) }.join
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
    'Past replies are unavailable right now.'
  end

  private

  def past_replies(query)
    @last_source = @source
    return index_past_replies_with_fallback(query) if @source == :index

    database_past_replies(query)
  end

  def index_past_replies_with_fallback(query)
    index_past_replies(query)
  rescue *INDEX_FALLBACK_ERRORS => e
    raise unless @fallback_to_database

    Rails.logger.warn("[CAPTAIN][SearchPastReplies] account=#{@account.id} index unavailable, falling back to database: #{e.message}")
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
    @last_source = :database
    database_past_replies(query)
  end

  def database_past_replies(query)
    candidate_ids = database_candidate_ids(query)
    return [] if candidate_ids.empty?

    ordered_verified_replies(candidate_ids).first(MAX_RESULTS)
  end

  def index_past_replies(query)
    filters = index_filters
    collected = []
    seen_ids = Set.new

    MAX_INDEX_PAGES.times do |page|
      candidate_ids = self.class.candidate_message_ids(query, where: filters, offset: page * CANDIDATE_LIMIT)
      break if candidate_ids.empty?

      ordered_verified_replies(candidate_ids).each do |reply|
        next unless seen_ids.add?(reply.id)

        collected << reply
        return collected if collected.size >= MAX_RESULTS
      end

      break if candidate_ids.size < CANDIDATE_LIMIT
    end

    collected
  end

  def ordered_verified_replies(candidate_ids)
    replies = verified_replies(candidate_ids).index_by(&:id)
    candidate_ids.filter_map { |id| replies[id] }
  end

  def index_filters
    filters = {
      account_id: @account.id,
      message_type: 'outgoing',
      private: false,
      sender_type: 'User',
      conversation_id: { not: @conversation.id },
      created_at: { gte: Limits.search_time_range_limit_days.days.ago }
    }
    return filters if administrator? || member_of_any_team?

    filters.merge(inbox_id: @user.inboxes.where(account_id: @account.id).pluck(:id))
  end

  def administrator?
    @account.account_users.find_by(user_id: @user.id)&.administrator?
  end

  def member_of_any_team?
    @user.teams.exists?(account_id: @account.id)
  end

  def database_candidate_ids(query)
    words = query.scan(/[[:alnum:]]+/).select { |word| word.length >= MIN_WORD_LENGTH }.uniq.first(MAX_DATABASE_WORDS)
    return [] if words.empty?

    content = Message.arel_table[:content]
    relation = words.reduce(recent_agent_replies) { |scope, word| scope.where(content.matches("%#{Message.sanitize_sql_like(word)}%")) }
    relation.where(conversation_id: allowed_conversations.select(:id)).reorder(created_at: :desc, id: :desc).limit(CANDIDATE_LIMIT).pluck(:id)
  end

  def recent_agent_replies
    human_agent_replies(@account.messages)
      .where(Message.arel_table[:created_at].gteq(Limits.search_time_range_limit_days.days.ago))
      .where.not(conversation_id: @conversation.id)
  end

  def allowed_conversations
    accessible_conversations(account: @account, user: @user).where.not(id: @conversation.id)
  end

  def verified_replies(candidate_ids)
    human_agent_replies(Message.where(id: candidate_ids, account_id: @account.id))
      .where(conversation_id: allowed_conversations.select(:id))
      .includes(:conversation)
  end

  def human_agent_replies(relation)
    no_campaign = Arel::Nodes::InfixOperation.new(
      '->>', Message.arel_table[:additional_attributes], Arel::Nodes.build_quoted('campaign_id')
    ).eq(nil)

    relation.where(message_type: :outgoing, private: false, sender_type: 'User')
            .where.not(status: :failed)
            .not_forwarded
            .not_deleted
            .not_automated
            .where(no_campaign)
  end

  def format_reply(reply)
    question = answered_message(reply)
    text = "\n<past_reply conversation=\"#{reply.conversation.display_id}\" date=\"#{reply.created_at.to_date.iso8601}\">\n"
    text += "Customer: #{question.content_for_llm.to_s.truncate(TEXT_LIMIT)}\n" if question
    text + "Agent reply: #{reply.content_for_llm.to_s.truncate(TEXT_LIMIT)}\n</past_reply>\n"
  end

  def answered_message(reply)
    incoming = eligible_incoming_messages(reply.conversation)
    explicit_answered_message(incoming, reply) ||
      incoming.where(created_at: ...reply.created_at).reorder(created_at: :desc, id: :desc).first
  end

  def eligible_incoming_messages(conversation)
    conversation.messages.where(message_type: :incoming, private: false).not_forwarded.not_deleted
  end

  def explicit_answered_message(incoming, reply)
    target_id = reply.content_attributes['in_reply_to'].to_i
    return unless target_id.positive?

    incoming.find_by(id: target_id)
  end

  def log_search(result_count)
    Rails.logger.info(
      "[CAPTAIN][SearchPastReplies] account=#{@account.id} conversation=#{@conversation.display_id} " \
      "source=#{@last_source} search=#{@searches} results=#{result_count}"
    )
  end
end
