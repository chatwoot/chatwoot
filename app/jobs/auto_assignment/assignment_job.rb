class AutoAssignment::AssignmentJob < ApplicationJob
  queue_as :default

  IN_FLIGHT_TTL = 5.minutes
  LOCKED_ROW_RETRY_DELAY = 5.seconds
  LOCKED_ROW_MAX_RETRIES = 3

  # Coalesce per inbox: at most one AssignmentJob per inbox is in-flight
  # (queued or running) at any time. The marker carries a token so a job only
  # releases its own claim (a newer job may have taken it after a TTL lapse).
  def self.enqueue_for_inbox(inbox_id, wait: nil, attempt: nil)
    key = format(::Redis::Alfred::AUTO_ASSIGNMENT_IN_FLIGHT_KEY, inbox_id: inbox_id)
    token = SecureRandom.uuid
    return false unless ::Redis::Alfred.set(key, token, nx: true, ex: IN_FLIGHT_TTL)

    # attempt is sent only on a retry, so first runs keep the arguments workers on the previous release accept
    job_args = { inbox_id: inbox_id, token: token, attempt: attempt }.compact
    return true if set(wait: wait).perform_later(**job_args)

    # Enqueue was halted; release our own claim so the inbox isn't gated until the TTL.
    ::Redis::Alfred.delete_if_equals(key, token)
    false
  rescue StandardError
    # Enqueue raised after we claimed the gate; release our own claim, then re-raise.
    ::Redis::Alfred.delete_if_equals(key, token)
    raise
  end

  def perform(inbox_id:, token: nil, attempt: 0)
    locked_conversation_ids = assign_inbox(inbox_id, token)
    retry_locked_rows(inbox_id, attempt) if locked_conversation_ids.present?
  end

  private

  # Returns the conversations skipped because their row was locked during the claim
  def assign_inbox(inbox_id, token)
    inbox = Inbox.find_by(id: inbox_id)
    return unless inbox

    service = AutoAssignment::AssignmentService.new(inbox: inbox)
    assigned_count = service.perform_bulk_assignment(limit: bulk_assignment_limit)
    log_assignment(inbox.id, assigned_count, service)
    service.locked_conversation_ids
  rescue StandardError => e
    Rails.logger.error "Bulk assignment failed for inbox #{inbox_id}: #{e.message}"
    raise e if Rails.env.test?
  ensure
    release_in_flight(inbox_id, token)
  end

  # Runs after the in-flight marker is released, otherwise the gate would refuse the retry.
  # Nothing else re-runs assignment until the next inbox event or the periodic sweep.
  def retry_locked_rows(inbox_id, attempt)
    return if attempt >= LOCKED_ROW_MAX_RETRIES

    self.class.enqueue_for_inbox(inbox_id, wait: LOCKED_ROW_RETRY_DELAY, attempt: attempt + 1)
  end

  # Support tooling greps the "Assigned N conversations for inbox <id>" prefix; keep it stable
  def log_assignment(inbox_id, assigned_count, service)
    message = "Assigned #{assigned_count} conversations for inbox #{inbox_id}"
    message += " (#{describe_skips(service.skipped)})" if assigned_count.zero?
    Rails.logger.info message
  end

  def describe_skips(skipped)
    skipped.map { |reason, ids| ids.empty? ? reason.to_s : "#{reason}: #{ids.join(', ')}" }.join('; ')
  end

  # Release the in-flight marker only if we still own it. The atomic
  # compare-and-delete ensures a job whose TTL lapsed can't delete a newer
  # job's claim. Tokenless (pre-deploy) jobs never claimed a key, so skip.
  def release_in_flight(inbox_id, token)
    return if token.nil?

    key = format(::Redis::Alfred::AUTO_ASSIGNMENT_IN_FLIGHT_KEY, inbox_id: inbox_id)
    ::Redis::Alfred.delete_if_equals(key, token)
  end

  def bulk_assignment_limit
    ENV.fetch('AUTO_ASSIGNMENT_BULK_LIMIT', 100).to_i
  end
end
