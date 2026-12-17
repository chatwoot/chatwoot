class AutoAssignment::AssignmentService
  pattr_initialize [:inbox!]

  # Why the last run left conversations unassigned: reason => conversation ids (empty for a run-level reason)
  attr_reader :skipped

  def perform_bulk_assignment(limit: 100)
    @skipped = {}
    return skip_run(:assignment_disabled) unless inbox.auto_assignment_v2_enabled?
    return skip_run(:assignment_disabled) unless inbox.enable_auto_assignment?

    conversations = unassigned_conversations(limit).to_a
    return skip_run(:no_candidate_conversations) if conversations.empty?
    return skip_run(:no_available_agents) if inbox.available_agents.empty?

    assigned_count = 0
    conversations.each do |conversation|
      assigned_count += 1 if perform_for_conversation(conversation)
    end
    assigned_count
  end

  # Conversations whose row another transaction held during the claim; worth another run shortly
  def locked_conversation_ids
    skipped.fetch(:row_locked, [])
  end

  private

  def perform_for_conversation(conversation)
    return skip_conversation(conversation, :not_assignable) unless assignable?(conversation)

    agent = find_available_agent(conversation)
    return skip_conversation(conversation, :no_eligible_agent) unless agent

    assign_conversation(conversation, agent)
  end

  def skip_run(reason)
    @skipped[reason] = []
    0
  end

  def skip_conversation(conversation, reason)
    (@skipped[reason] ||= []) << conversation.id
    false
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
      locked = lock_unassigned_row(conversation)
      next skip_failed_claim(conversation) unless locked

      locked.update!(assignee: agent)
      true
    end
  ensure
    Current.executed_by = nil
  end

  def lock_unassigned_row(conversation)
    inbox.conversations
         .where(id: conversation.id).unassigned
         .lock('FOR UPDATE SKIP LOCKED')
         .first
  end

  # SKIP LOCKED returns nothing both for a row another transaction holds and for one that is no
  # longer claimable; an unlocked read tells them apart so only the held row is retried.
  def skip_failed_claim(conversation)
    still_claimable = inbox.conversations.unassigned.open.exists?(id: conversation.id)
    skip_conversation(conversation, still_claimable ? :row_locked : :not_assignable)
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
