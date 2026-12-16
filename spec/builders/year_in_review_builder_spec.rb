require 'rails_helper'

RSpec.describe YearInReviewBuilder, type: :model do
  subject(:result) { described_class.new(account: account, user: user, year: year).build }

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:year) { 2026 }

  context 'when the user has no activity in the year' do
    it 'returns zero counts and no highlights' do
      expect(result).to eq(
        year: year,
        total_conversations: 0,
        replies_sent: 0,
        private_notes_sent: 0,
        resolved_conversations: 0,
        busiest_day: nil,
        busiest_hour: nil,
        avg_first_response_seconds: nil,
        csat: nil
      )
    end
  end

  context 'when the user has activity in the year' do
    let(:email_inbox) { create(:inbox, account: account, channel: create(:channel_email, account: account)) }
    let(:web_inbox) { create(:inbox, account: account) }
    let(:busiest_time) { Time.utc(year, 3, 10, 14, 0, 0) }
    let(:other_time) { Time.utc(year, 3, 11, 9, 0, 0) }
    let!(:email_conversation) { create(:conversation, account: account, inbox: email_inbox, assignee: user, created_at: busiest_time) }

    before do
      create(:conversation, account: account, inbox: email_inbox, assignee: user, created_at: busiest_time + 1.hour)
      create(:conversation, account: account, inbox: web_inbox, assignee: user, created_at: other_time)

      create_list(:message, 2, account: account, conversation: email_conversation, sender: user, message_type: :outgoing, created_at: busiest_time)
      create(:message, account: account, conversation: email_conversation, sender: user, message_type: :outgoing, created_at: other_time)
      create(:message, account: account, conversation: email_conversation, sender: user, message_type: :outgoing, private: true,
                       created_at: other_time)

      create(:reporting_event, account: account, user: user, name: 'conversation_resolved', value: 100, created_at: busiest_time)
      create(:reporting_event, account: account, user: user, name: 'first_response', value: 300, value_in_business_hours: 30,
                               created_at: busiest_time)
      create(:reporting_event, account: account, user: user, name: 'first_response', value: 910, value_in_business_hours: 91,
                               created_at: other_time)

      create(:csat_survey_response, account: account, conversation: email_conversation, assigned_agent: user, rating: 5, created_at: busiest_time)
      create(:csat_survey_response, account: account, conversation: email_conversation, assigned_agent: user, rating: 4, created_at: other_time)
    end

    it 'returns the year highlights' do
      expect(result).to eq(
        year: year,
        total_conversations: 3,
        replies_sent: 3,
        private_notes_sent: 1,
        resolved_conversations: 1,
        busiest_day: { date: '2026-03-10', count: 2 },
        busiest_hour: 14,
        avg_first_response_seconds: 605,
        csat: { total: 2, average_rating: 4.5, five_star_count: 1 }
      )
    end

    it 'ignores activity outside the year and from other agents' do
      other_agent = create(:user, account: account)
      create(:conversation, account: account, assignee: user, created_at: Time.utc(year - 1, 12, 31, 12))
      create(:conversation, account: account, assignee: other_agent, created_at: busiest_time)
      create(:reporting_event, account: account, user: user, name: 'first_response', value: 9999, value_in_business_hours: 9999,
                               created_at: Time.utc(year - 1, 6, 1))
      create(:message, account: account, conversation: email_conversation, sender: other_agent, message_type: :outgoing, private: true,
                       created_at: busiest_time)

      expect(result[:total_conversations]).to eq(3)
      expect(result[:private_notes_sent]).to eq(1)
      expect(result[:avg_first_response_seconds]).to eq(605)
    end

    it 'leaves out the metrics whose queries time out and keeps the rest' do
      builder = described_class.new(account: account, user: user, year: year)
      timeout = ActiveRecord::QueryCanceled.new('canceling statement due to statement timeout')
      allow(builder).to receive(:replies).and_raise(timeout)
      allow(builder).to receive(:average_first_response_seconds).and_raise(timeout)

      expect(builder.build).to eq(
        year: year,
        total_conversations: 3,
        replies_sent: nil,
        private_notes_sent: 1,
        resolved_conversations: 1,
        busiest_day: { date: '2026-03-10', count: 2 },
        busiest_hour: nil,
        avg_first_response_seconds: nil,
        csat: { total: 2, average_rating: 4.5, five_star_count: 1 }
      )
    end

    it 'counts the year and groups days in UTC' do
      create(:conversation, account: account, assignee: user, created_at: Time.utc(year, 12, 31, 23, 30))
      create(:conversation, account: account, assignee: user, created_at: Time.utc(year + 1, 1, 1, 0, 30))

      expect(result[:total_conversations]).to eq(4)
    end
  end
end
