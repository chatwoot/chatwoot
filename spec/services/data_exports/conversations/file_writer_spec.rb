require 'rails_helper'
require 'open3'

RSpec.describe DataExports::Conversations::FileWriter do
  let(:columns) { %w[conversation_display_id contact_name labels] }
  let(:options) { { 'schema_version' => 1, 'columns' => columns, 'include_message_history' => false } }
  let(:export) { DataExport.new(id: 15, account_id: 2, export_options: options) }
  let(:row) { columns.zip([1, "=danger\nline", ['inbox']]).to_h }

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
    expect(CSV.parse(csv).second).to eq(['1', "'=danger\nline", '["inbox"]'])
    export.export_options['include_message_history'] = true
    generate_file do |io|
      expect(Open3.capture2('unzip', '-p', io.path, 'conversations.csv').first.b).to eq(csv)
      expect(JSON.parse(Open3.capture2('unzip', '-p', io.path, 'manifest.json').first).fetch('counts')).to eq('conversations' => 1, 'messages' => 1)
    end
  end
end
