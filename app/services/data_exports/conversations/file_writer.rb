require 'zip'

class DataExports::Conversations::FileWriter
  FILES = { conversations: 'conversations.csv', messages: 'messages.jsonl' }.freeze
  CSV_HEADERS = {
    'conversation_display_id' => 'conversation.display_id',
    'status' => 'conversation.status',
    'priority' => 'conversation.priority',
    'labels' => 'conversation.labels',
    'created_at' => 'conversation.created_at',
    'last_activity_at' => 'conversation.last_activity_at',
    'last_resolved_at' => 'conversation.last_resolved_at',
    'first_reply_at' => 'conversation.first_reply_at',
    'first_response_time_seconds' => 'conversation.first_response_time_seconds',
    'avg_next_response_time_seconds' => 'conversation.avg_next_response_time_seconds',
    'resolution_time_seconds' => 'conversation.resolution_time_seconds',
    'contact_id' => 'contact.id',
    'contact_name' => 'contact.name',
    'contact_phone_number' => 'contact.phone_number',
    'contact_email' => 'contact.email',
    'contact_country' => 'contact.country',
    'inbox_name' => 'inbox.name',
    'channel' => 'inbox.channel',
    'assignee_name' => 'assignee.name',
    'team_name' => 'team.name',
    'sla_policy_name' => 'sla_policy.name',
    'sla_status' => 'applied_sla.status',
    'last_captain_handoff_at' => 'conversation.last_captain_handoff_at'
  }.freeze

  def initialize(export)
    @export = export
    @options = export.export_options
    raise ArgumentError, 'Unsupported export file version.' unless @options.fetch('schema_version') == 1
  end

  def csv_row(io, values)
    columns = @options.fetch('columns')
    CSVSafe.new(io) << values.fetch_values(*columns).map { |value| value.is_a?(Array) ? JSON.generate(value) : value }
  end

  def write
    Dir.mktmpdir('conversation-export') do |dir|
      csv = File.join(dir, FILES.fetch(:conversations))
      File.open(csv, 'wb') do |io|
        io.write("\uFEFF")
        CSVSafe.new(io) << csv_headers
        yield(:conversations, io)
      end
      return deliver(csv, 'csv') { |*args| yield(:publish, *args) } unless @options.fetch('include_message_history')

      messages = File.join(dir, FILES.fetch(:messages))
      File.open(messages, 'wb') { |io| yield(:messages, io) }
      counts = { conversations: CSV.foreach(csv, headers: true).count, messages: File.foreach(messages).count }
      archive = archive_files(dir, counts)
      deliver(archive, 'zip') { |*args| yield(:publish, *args) }
    end
  end

  private

  def csv_headers
    CSV_HEADERS.fetch_values(*@options.fetch('columns'))
  end

  def deliver(path, extension)
    File.open(path, 'rb') do |file|
      yield file, "conversations-v1-#{@export.id}.#{extension}", extension == 'zip' ? 'application/zip' : 'text/csv'
    end
  end

  def archive_files(dir, counts)
    path = File.join(dir, 'export.zip')
    Zip::OutputStream.open(path) do |zip|
      FILES.each_value do |name|
        zip.put_next_entry(name)
        File.open(File.join(dir, name), 'rb') { |source| IO.copy_stream(source, zip) }
      end
      zip.put_next_entry('manifest.json')
      zip.write(JSON.generate(schema_version: 1, export_id: @export.id, account_id: @export.account_id, generated_at: Time.current.utc.iso8601(6),
                              conversation_columns: @options.fetch('columns'), conversation_headers: csv_headers, files: FILES, counts: counts))
    end
    path
  end
end
