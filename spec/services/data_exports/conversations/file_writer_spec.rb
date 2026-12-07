require 'rails_helper'
require 'open3'

RSpec.describe DataExports::Conversations::FileWriter do
  let(:columns) { %w[conversation_display_id contact_country contact_name labels contact_id contact_email contact_phone_number] }
  let(:headers) { %w[conversation.display_id contact.country contact.name conversation.labels contact.id contact.email contact.phone_number] }
  let(:options) { { 'schema_version' => 1, 'columns' => columns, 'include_message_history' => false } }
  let(:export) { DataExport.new(id: 15, account_id: 2, export_options: options) }
  let(:row) do
    { 'conversation_display_id' => 1, 'contact_id' => 8, 'contact_name' => "=danger\nline", 'contact_email' => 'alex@example.test',
      'contact_phone_number' => '5550100', 'contact_country' => 'Canada', 'labels' => ['inbox'] }
  end

  def generate_file
    writer = described_class.new(export)
    writer.write do |part, io, *_|
      case part
      when :conversations then writer.csv_row(io, row)
      when :messages then io.puts(JSON.generate(content: "two\nlines"))
      when :publish then yield(io)
      end
    end
  end

  it 'packages an identical protected CSV and one physical JSON line with the actual counts' do
    csv = generate_file(&:read)
    expect(csv).to start_with("\uFEFF".b)
    values = ['1', 'Canada', "'=danger\nline", '["inbox"]', '8', 'alex@example.test', '5550100']
    expect(CSV.parse(csv.delete_prefix("\uFEFF".b))).to eq([headers, values])
    export.export_options['include_message_history'] = true
    generate_file do |io|
      expect(Open3.capture2('unzip', '-p', io.path, 'conversations.csv').first.b).to eq(csv)
      manifest = JSON.parse(Open3.capture2('unzip', '-p', io.path, 'manifest.json').first)
      expect(manifest).to include('conversation_columns' => columns, 'conversation_headers' => headers,
                                  'counts' => { 'conversations' => 1, 'messages' => 1 })
    end
  end
end
