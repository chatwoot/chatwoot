require 'rails_helper'
require 'open3'

RSpec.describe DataExports::Conversations::FileWriter do
  let(:columns) { %w[conversation_display_id contact_country contact_name labels contact_id contact_email contact_phone_number] }
  let(:headers) { %w[conversation.display_id contact.country contact.name conversation.labels contact.id contact.email contact.phone_number] }
  let(:options) { { 'schema_version' => 1, 'columns' => columns, 'include_message_history' => false } }
  let(:export) { DataExport.new(id: 15, account_id: 2, export_options: options, processed_records: 1) }
  let(:writer) { described_class.new(export) }
  let(:transcript) { ["two\nlines", 'another reply'].map { |text| "#{JSON.generate(content: text)}\n" }.join }
  let(:row) do
    { 'conversation_display_id' => 1, 'contact_id' => 8, 'contact_name' => "=danger\nline", 'contact_email' => 'alex@example.test',
      'contact_phone_number' => '5550100', 'contact_country' => 'Canada', 'labels' => ['inbox'] }
  end

  def each_fragment_chunk(kind)
    if kind == :conversations
      csv = StringIO.new
      writer.csv_row(csv, row)
      yield csv.string
    else
      yield transcript.byteslice(0, 5)
      yield transcript.byteslice(5..)
    end
  end

  it 'streams the same protected CSV and counts JSONL records across chunk boundaries' do
    csv, filename, type = writer.write(fragments: method(:each_fragment_chunk)) { |io, name, mime| [io.read, name, mime] }
    expect([filename, type]).to eq(['conversations-v1-15.csv', 'text/csv'])
    expect(csv).to start_with("\uFEFF".b)
    values = ['1', 'Canada', "'=danger\nline", '["inbox"]', '8', 'alex@example.test', '5550100']
    expect(CSV.parse(csv.delete_prefix("\uFEFF".b))).to eq([headers, values])
    export.export_options['include_message_history'] = true
    writer.write(fragments: method(:each_fragment_chunk)) do |io|
      expect(Open3.capture2('unzip', '-p', io.path, 'messages.jsonl').first).to eq(transcript)
      expect(Open3.capture2('unzip', '-p', io.path, 'conversations.csv').first.b).to eq(csv)
      manifest = JSON.parse(Open3.capture2('unzip', '-p', io.path, 'manifest.json').first)
      expect(manifest).to include('conversation_columns' => columns, 'conversation_headers' => headers,
                                  'counts' => { 'conversations' => 1, 'messages' => 2 })
    end
  end
end
