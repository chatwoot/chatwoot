require 'digest'

class Imap::DeletedMessageTracker
  TTL = 2.days.to_i

  pattr_initialize [:inbox!]

  def record(source_ids)
    return unless inbox.email?

    keys = source_ids.compact_blank.map { |source_id| redis_key(source_id) }
    return if keys.blank?

    Redis::Alfred.pipelined do |pipeline|
      keys.each { |key| pipeline.set(key, true, ex: TTL) }
    end
  end

  # Returns the subset of source_ids recorded as deleted, using one pipelined round trip.
  def deleted_ids(source_ids)
    return Set.new if source_ids.blank?

    found = Redis::Alfred.pipelined do |pipeline|
      source_ids.each { |source_id| pipeline.exists?(redis_key(source_id)) }
    end
    source_ids.zip(found).filter_map { |source_id, deleted| source_id if deleted }.to_set
  end

  private

  def redis_key(source_id)
    format(Redis::RedisKeys::IMAP_DELETED_MESSAGE, inbox_id: inbox.id, message_id_digest: Digest::SHA256.hexdigest(source_id))
  end
end
