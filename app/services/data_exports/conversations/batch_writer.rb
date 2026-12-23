class DataExports::Conversations::BatchWriter
  def initialize(export, batch)
    @export = export
    @batch = batch
    @staging = DataExports::Staging.new(export, batch.run_id)
  end

  def write!
    prefix = @staging.new_prefix(@batch)
    Tempfile.create('conversation-rows') do |csv|
      Tempfile.create('conversation-messages') do |messages|
        transcript = messages if @export.export_options.fetch('include_message_history')
        page = DataExports::Conversations::PageWriter.new(@export, @batch, csv, transcript)
        page.write
        return false unless @export.reload.owns_run?(@batch.run_id)

        raise Pundit::NotAuthorizedError unless @export.requester_authorized?

        @staging.upload(prefix, :conversations, csv)
        @staging.upload(prefix, :messages, messages) if transcript
        @accepted = @batch.commit_page!(prefix: prefix, next_cursor: page.cursor, finished_count: page.finished_count,
                                        skipped_count: page.skipped_count)
      end
    end
    @accepted
  ensure
    # If the transaction outcome is uncertain (e.g. a lost DB connection), leave cleanup to the terminal-run sweep.
    @staging.discard(prefix) if @accepted == false
  end
end
