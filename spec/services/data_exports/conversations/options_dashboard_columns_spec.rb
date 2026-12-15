require 'rails_helper'

RSpec.describe DataExports::Conversations::Options do
  it 'keeps the dashboard column picker and its defaults aligned with the CSV writer' do
    path = Rails.root.join('app/javascript/dashboard/routes/dashboard/settings/reports/conversationExports/columns.json')
    picker = JSON.parse(path.read)
    expect(picker.fetch('defaults')).to eq(described_class::DEFAULT_COLUMNS)
    expect(picker.fetch('base')).to match_array(described_class::COLUMNS)
    account = create(:account)
    account.enable_features!('sla', 'captain_integration')
    options = described_class.new(account: account, options: { data_type: 'conversations' })
    expected = picker.fetch('base')
    expected += picker.fetch('sla') + picker.fetch('captain') if ChatwootApp.enterprise?
    expect(options.available_columns).to match_array(expected)
  end
end
