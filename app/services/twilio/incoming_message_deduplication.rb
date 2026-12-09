# Twilio can deliver the same inbound message more than once: a retried callback, a replayed callback,
# or two deliveries of one callback arriving at the same moment. Each message is stored once per inbox.
module Twilio::IncomingMessageDeduplication
  private

  # Twilio sends the message id as MessageSid and its deprecated alias SmsSid.
  # SmsSid comes first so messages stored before this change keep matching.
  def message_sid
    @message_sid ||= [params[:SmsSid], params[:MessageSid]].map { |sid| sid.to_s.strip }.find(&:present?)
  end

  # Bypasses the query cache, which can still hold the answer from before the lock was taken.
  def message_already_received?
    message_sid.present? && Message.uncached { inbox.messages.exists?(source_id: message_sid) }
  end

  # Deliveries of one message to one inbox take turns on a transaction-scoped advisory lock.
  # A later delivery waits for the earlier one to commit, then finds its message and stores nothing.
  # Postgres releases the lock on commit or rollback, so a failed attempt leaves nothing behind and a retry still stores the message.
  def store_once
    ActiveRecord::Base.transaction do
      lock_message_sid
      next if message_already_received?

      yield
    end
  end

  def lock_message_sid
    return if message_sid.blank?

    sid_key = Digest::SHA256.digest(message_sid).unpack1('l>')
    lock = Arel::Nodes::NamedFunction.new(
      'pg_advisory_xact_lock', [Arel::Nodes.build_quoted(inbox.id), Arel::Nodes.build_quoted(sid_key)]
    )
    ActiveRecord::Base.connection.select_value(Arel::SelectManager.new.project(lock))
  end
end
