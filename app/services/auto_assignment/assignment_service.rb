class AutoAssignment::AssignmentService
  pattr_initialize [:inbox!]

  def perform_bulk_assignment(limit: 100)
    return 0 unless inbox.auto_assignment_v2_enabled?
    return 0 unless inbox.enable_auto_assignment?

    conversations = unassigned_conversations(limit).to_a
    return 0 if conversations.empty?
    return 0 if inbox.available_agents.empty?

    assign_in_batches(conversations, limit)
  end

  private

  # A run looks up an agent at most once for each team with no agent that has room, plus once for a conversation
  # without a team, which ends the run. It reads another batch only after a full batch that assigned a conversation
  # or exhausted a team, and a run that fits in one batch reads and looks up no more than a single pass does.
  def assign_in_batches(conversations, limit)
    assigned_count = 0
    batch_size = limit
    exhausted_team_ids = Set.new
    loop do
      exhausted_before = exhausted_team_ids.size
      assigned_in_batch = assign_batch(conversations, exhausted_team_ids)
      assigned_count += assigned_in_batch
      progressed = assigned_in_batch.positive? || exhausted_team_ids.size > exhausted_before
      # A short batch already held every conversation the run could still reach
      break unless progressed && conversations.size == batch_size && assigned_count < limit && exhausted_team_ids.exclude?(nil)

      batch_size = limit - assigned_count
      conversations = unassigned_conversations(batch_size).where(outside_teams(exhausted_team_ids)).to_a
    end
    assigned_count
  end

  def assign_batch(conversations, exhausted_team_ids)
    assigned_count = 0
    conversations.each do |conversation|
      next if exhausted_team_ids.include?(conversation.team_id)

      assigned_count += 1 if perform_for_conversation(conversation, exhausted_team_ids)
      # nil stands for conversations without a team: no agent in the inbox has room
      break if exhausted_team_ids.include?(nil)
    end
    assigned_count
  end

  # Conversations without a team stay in; NOT IN alone would drop their NULL team_id
  def outside_teams(team_ids)
    team_id = Conversation.arel_table[:team_id]
    team_id.eq(nil).or(team_id.not_in(team_ids.to_a))
  end

  # Whether an agent has room depends on the conversation only through its team, so a conversation
  # that finds no agent adds its team to exhausted_team_ids for the rest of the run
  def perform_for_conversation(conversation, exhausted_team_ids = Set.new)
    return false unless assignable?(conversation)

    agent = find_available_agent(conversation)
    unless agent
      exhausted_team_ids << conversation.team_id
      return false
    end

    assign_conversation(conversation, agent)
  end

  def assignable?(conversation)
    conversation.status == 'open' &&
      conversation.assignee_id.nil?
  end

  def unassigned_conversations(limit)
    scope = inbox.conversations.unassigned.open

    # Skip stale backlog with no activity beyond the age threshold
    policy = inbox.assignment_policy
    scope = apply_age_exclusions(scope, age_exclusion_hours(policy))

    # Apply conversation priority using assignment policy if available
    scope = if policy&.longest_waiting?
              scope.reorder(last_activity_at: :asc, created_at: :asc)
            else
              scope.reorder(created_at: :asc)
            end

    scope.limit(limit)
  end

  def age_exclusion_hours(policy)
    return policy.exclude_older_than_hours if policy

    AssignmentPolicy::DEFAULT_EXCLUDE_OLDER_THAN_HOURS
  end

  def apply_age_exclusions(scope, hours_threshold)
    return scope if hours_threshold.blank?

    hours = hours_threshold.to_i
    return scope unless hours.positive?

    # Use last_activity_at so reopened/active conversations aren't excluded by their original created_at
    scope.where('conversations.last_activity_at >= ?', hours.hours.ago)
  end

  def find_available_agent(conversation = nil)
    agents = filter_agents_by_team(inbox.available_agents, conversation)
    return nil if agents.nil?

    agents = filter_agents_by_rate_limit(agents)
    return nil if agents.empty?

    round_robin_selector.select_agent(agents)
  end

  def filter_agents_by_team(agents, conversation)
    return agents if conversation&.team_id.blank?

    team = conversation.team
    return nil if team.blank? || team.allow_auto_assign.blank?

    team_member_ids = team.members.ids
    agents.where(user_id: team_member_ids)
  end

  def filter_agents_by_rate_limit(agents)
    agents.select do |agent_member|
      rate_limiter = build_rate_limiter(agent_member.user)
      rate_limiter.within_limit?
    end
  end

  def assign_conversation(conversation, agent)
    return false unless claim_and_assign(conversation, agent)

    conversation.reload

    rate_limiter = build_rate_limiter(agent)
    rate_limiter.track_assignment(conversation)

    dispatch_assignment_event(conversation, agent)
    true
  end

  # Atomically claim the row so two bulk runs that overlap (the in-flight gate
  # is best-effort and can lapse on TTL) can't both assign the same conversation.
  def claim_and_assign(conversation, agent)
    Current.executed_by = inbox.assignment_policy || inbox

    Conversation.transaction do
      locked = inbox.conversations
                    .where(id: conversation.id).unassigned
                    .lock('FOR UPDATE SKIP LOCKED')
                    .first
      next false unless locked

      locked.update!(assignee: agent)
      true
    end
  ensure
    Current.executed_by = nil
  end

  def dispatch_assignment_event(conversation, agent)
    Rails.configuration.dispatcher.dispatch(
      Events::Types::ASSIGNEE_CHANGED,
      Time.zone.now,
      conversation: conversation,
      user: agent
    )
  end

  def build_rate_limiter(agent)
    AutoAssignment::RateLimiter.new(inbox: inbox, agent: agent)
  end

  def round_robin_selector
    @round_robin_selector ||= AutoAssignment::RoundRobinSelector.new(inbox: inbox)
  end
end

AutoAssignment::AssignmentService.prepend_mod_with('AutoAssignment::AssignmentService')
