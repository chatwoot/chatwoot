class DataExports::ConversationsJob < ApplicationJob
  queue_as :low

  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    job.fail_attempt(error)
  end

  def perform(export, run_id, batch_id = nil)
    return unless current_conversation_run?(export, run_id)

    DataExports::Conversations::BatchSelection.new(export, run_id).prepare! if export.pending?
    return unless export.reload.owns_run?(run_id)

    raise Pundit::NotAuthorizedError unless export.requester_authorized?

    batches = DataExportBatch.for_run(export, run_id)
    if batch_id
      write_batch(export, run_id, batches, batch_id)
    else
      dispatch_or_publish(export, run_id, batches)
    end
  rescue Pundit::NotAuthorizedError => e
    fail_attempt(e)
  end

  def fail_attempt(error)
    export, run_id, batch_id = arguments
    export.with_lock do
      next unless export.active_run_id == run_id && (export.pending? || export.processing?)
      next if batch_id && !DataExportBatch.for_run(export, run_id).unfinished.exists?(id: batch_id)

      export.update!(status: :failed, completed_at: Time.current, error_message: failure_message(error))
    end
    DataExports::CleanupJob.perform_later(export.id, run_id)
    Rails.error.report(error, handled: true) unless error.is_a?(Pundit::NotAuthorizedError)
  end

  private

  def failure_message(error)
    return DataExports::ContactsJob::ACCESS_REVOKED_MESSAGE if error.is_a?(Pundit::NotAuthorizedError)

    'The conversation export could not finish.'
  end

  def current_conversation_run?(export, run_id)
    export.reload.active_run_id == run_id && export.data_type == 'conversations'
  end

  def write_batch(export, run_id, batches, batch_id)
    batch = batches.unfinished.find_by(id: batch_id)
    return unless batch && DataExports::Conversations::BatchWriter.new(export, batch).write!

    next_page = batches.find_by(group_position: batch.group_position, page_position: batch.page_position + 1)
    next_group = batches.find_by(group_position: batch.group_position + 1, page_position: 0) unless next_page
    self.class.perform_later(export, run_id, (next_page || next_group)&.id)
  end

  def dispatch_or_publish(export, run_id, batches)
    pending = batches.unfinished.ordered.first
    return self.class.perform_later(export, run_id, pending.id) if pending

    DataExports::Conversations::Assembly.new(export, run_id).publish!
    DataExports::CleanupJob.perform_later(export.id, run_id)
  end
end
