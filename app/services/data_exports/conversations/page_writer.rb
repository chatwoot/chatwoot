class DataExports::Conversations::PageWriter
  MESSAGE_LIMIT = 250
  BYTE_LIMIT = 4.megabytes

  attr_reader :cursor, :finished_count, :skipped_count

  def initialize(export, batch, csv, transcript)
    @export = export
    @ids = batch.group_ids
    @cursor = batch.start_cursor || { 'index' => 0 }
    @csv = csv
    @transcript = transcript
    @finished_count = @skipped_count = @message_count = 0
    @files = DataExports::Conversations::FileWriter.new(export)
  end

  def write
    offset = @cursor.fetch('index')
    ids = @ids.drop(offset)
    rows = conversation_rows(ids)
    messages = DataExports::Conversations::PageMessages.new(@export.account, ids, @cursor) if @transcript
    ids.each_with_index do |id, index|
      return @cursor if full?
      return @cursor unless write_conversation(rows[id], messages)

      @cursor = { 'index' => offset + index + 1 }
    end
    @cursor = nil
  end

  private

  def conversation_rows(ids)
    columns = @export.export_options.fetch('columns') | ['conversation_id']
    DataExports::Conversations::Rows.new(account: @export.account, columns: columns).for_ids(ids).index_by { |row| row.fetch('conversation_id') }
  end

  def write_conversation(row, messages)
    unless row
      # A conversation deleted after selection can have its CSV record in an earlier committed page.
      @cursor.key?('id') ? @finished_count += 1 : @skipped_count += 1
      return true
    end
    @files.csv_row(@csv, row) unless @cursor.key?('id')
    return false if messages && !write_messages(row, messages)

    @finished_count += 1
    true
  end

  def write_messages(row, messages)
    messages.each(row.fetch('conversation_id'), @cursor) do |message|
      # Always make progress on the first message, even if one record alone exceeds the byte target.
      return false if @cursor.key?('id') && full?

      record = DataExports::Conversations::Transcript.record(message, row.fetch('conversation_display_id'))
      @transcript.puts(JSON.generate(record))
      @message_count += 1
      @cursor = { 'index' => @cursor.fetch('index'), 'created_at' => message.created_at.utc.iso8601(6), 'id' => message.id }
    end
    true
  end

  def full?
    @message_count >= MESSAGE_LIMIT || @csv.size + (@transcript&.size || 0) >= BYTE_LIMIT
  end
end
