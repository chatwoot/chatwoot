require 'zip'

class DataExports::Conversations::FileWriter
  FILES = { conversations: 'conversations.csv', messages: 'messages.jsonl' }.freeze
  CONTACT_HEADERS = {
    'contact_id' => 'Contact ID',
    'contact_name' => 'Contact name',
    'contact_phone_number' => 'Contact phone',
    'contact_email' => 'Contact email',
    'contact_country' => 'Contact country'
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
    @options.fetch('columns').map { |key| CONTACT_HEADERS.fetch(key, key) }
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
