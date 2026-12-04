class DataExports::Conversations::Assembly
  class Superseded < StandardError; end

  def initialize(export, run_id)
    @export = export
    @run_id = run_id
    @batches = DataExportBatch.for_run(export, run_id)
    @staging = DataExports::Staging.new(export, run_id)
    @checked_at = Time.current
  end

  def publish!
    return if @batches.unfinished.exists?
    raise 'Export record count does not match completed batches.' unless @export.processed_records == @export.total_records

    DataExports::Conversations::FileWriter.new(@export).write(progress: method(:heartbeat)) do |kind, io, name, type|
      if kind == :publish
        stream = DataExports::Conversations::UploadStream.new(io) { heartbeat }
        DataExports::Publication.new(@export, @run_id).publish!(stream, name, type)
      else
        copy_fragments(kind, io)
      end
    end
  rescue Superseded
    false
  end

  private

  def copy_fragments(kind, io)
    @batches.find_each(cursor: [:group_position, :page_position, :id]) do |batch|
      @staging.download(batch.storage_prefix, kind) do |chunk|
        io.write(chunk)
        heartbeat
      end
    end
  end

  def heartbeat
    return unless @checked_at <= 1.minute.ago

    @export.with_lock do
      raise Superseded unless @export.owns_run?(@run_id)
      raise Pundit::NotAuthorizedError unless @export.requester_authorized?

      @export.update!(updated_at: Time.current)
    end
    @checked_at = Time.current
  end
end
