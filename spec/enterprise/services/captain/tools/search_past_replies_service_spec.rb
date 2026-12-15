require 'rails_helper'

RSpec.describe Captain::Tools::SearchPastRepliesService do
  subject(:tool) { described_class.new(account: account, user: agent, conversation: current_conversation) }

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:current_conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:past_conversation) { create(:conversation, account: account, inbox: inbox) }
  let!(:reply) do
    create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                     content: 'Open Contacts and click Export.', created_at: 1.day.ago)
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:message, account: account, conversation: past_conversation, message_type: :incoming, content: 'How do I export contacts?',
                     created_at: 2.days.ago)
  end

  def stub_index(*messages)
    allow(described_class).to receive(:candidate_message_ids).and_return(messages.map(&:id))
  end

  it 'returns the agent reply, the customer message it answered and the conversation' do
    stub_index(reply)

    result = tool.execute(query: 'export contacts')

    expect(result).to include("<past_reply conversation=\"#{past_conversation.display_id}\"")
    expect(result).to include('Customer: How do I export contacts?')
    expect(result).to include('Agent reply: Open Contacts and click Export.')
  end

  it 'searches the index with filters set by the server, limited to the search window and the agent inboxes' do
    stub_index

    freeze_time do
      tool.execute(query: 'export contacts')

      expect(described_class).to have_received(:candidate_message_ids).with(
        'export contacts',
        where: { account_id: account.id, message_type: 'outgoing', private: false, sender_type: 'User',
                 conversation_id: { not: current_conversation.id },
                 created_at: { gte: Limits.search_time_range_limit_days.days.ago }, inbox_id: [inbox.id] },
        offset: 0
      )
    end
  end

  it 'searches every inbox for an administrator' do
    admin = create(:user, account: account, role: :administrator)
    stub_index

    described_class.new(account: account, user: admin, conversation: current_conversation).execute(query: 'export contacts')

    expect(described_class).to have_received(:candidate_message_ids).with('export contacts', where: hash_excluding(:inbox_id), offset: 0)
  end

  it 'includes team-accessible conversations outside the agent inboxes while still verifying permissions' do
    team = create(:team, account: account)
    create(:team_member, team: team, user: agent)
    other_inbox = create(:inbox, account: account)
    team_conversation = create(:conversation, account: account, inbox: other_inbox, team: team)
    team_reply = create(:message, account: account, conversation: team_conversation, message_type: :outgoing, sender: agent,
                                  content: 'Team answer for export.')
    hidden_conversation = create(:conversation, account: account, inbox: other_inbox)
    hidden_reply = create(:message, account: account, conversation: hidden_conversation, message_type: :outgoing, sender: agent,
                                    content: 'Hidden answer in another inbox.')
    stub_index(hidden_reply, team_reply)

    result = tool.execute(query: 'export contacts')

    expect(described_class).to have_received(:candidate_message_ids).with('export contacts', where: hash_excluding(:inbox_id), offset: 0)
    expect(result).to include('Agent reply: Team answer for export.')
    expect(result).not_to include('Hidden answer')
  end

  it 'ignores scope arguments the model adds' do
    stub_index

    tool.execute(query: 'export contacts', account_id: create(:account).id, conversation_id: 1)

    expect(described_class).to have_received(:candidate_message_ids).with('export contacts', where: hash_including(account_id: account.id), offset: 0)
  end

  it 'drops a message from another account even if the index returns it' do
    other_account = create(:account)
    other_conversation = create(:conversation, account: other_account)
    other_reply = create(:message, account: other_account, conversation: other_conversation, message_type: :outgoing,
                                   content: 'Secret answer for another account.')
    stub_index(other_reply)

    expect(tool.execute(query: 'export contacts')).to eq('No past replies found for the given query')
  end

  it 'drops a conversation the agent cannot open' do
    hidden_inbox = create(:inbox, account: account)
    hidden_conversation = create(:conversation, account: account, inbox: hidden_inbox)
    hidden_reply = create(:message, account: account, conversation: hidden_conversation, message_type: :outgoing, sender: agent,
                                    content: 'Answer in an inbox the agent cannot see.')
    stub_index(hidden_reply)

    expect(tool.execute(query: 'export contacts')).to eq('No past replies found for the given query')
  end

  it 'drops private notes, bot replies and the current conversation' do
    note = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent, private: true,
                            content: 'Internal note.')
    bot_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing,
                                 sender: create(:agent_bot, account: account), content: 'Bot answer.')
    current_reply = create(:message, account: account, conversation: current_conversation, message_type: :outgoing, sender: agent,
                                     content: 'Answer in this conversation.')
    stub_index(note, bot_reply, current_reply)

    expect(tool.execute(query: 'export contacts')).to eq('No past replies found for the given query')
  end

  it 'drops forwarded emails, deleted replies, campaign broadcasts, automation messages and failed sends from past replies' do
    forwarded_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                       content: 'Forwarding supplier note for export.',
                                       content_attributes: { forwarded_message_id: 123 })
    deleted_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                     content: 'This message was deleted',
                                     content_attributes: { deleted: true })
    campaign_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                      content: 'Hi Jane, check out our export promo!',
                                      additional_attributes: { campaign_id: 42 })
    automation_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                        content: 'Automated export notice.',
                                        content_attributes: { automation_rule_id: 7 })
    failed_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                    status: :failed, content: 'Unsent export reply.')
    stub_index(forwarded_reply, deleted_reply, campaign_reply, automation_reply, failed_reply)

    expect(tool.execute(query: 'export contacts')).to eq('No past replies found for the given query')
  end

  it 'skips deleted customer messages when picking the question for a past reply' do
    create(:message, account: account, conversation: past_conversation, message_type: :incoming,
                     content: 'This message was deleted', content_attributes: { deleted: true }, created_at: 3.minutes.ago)
    stub_index(reply)

    result = tool.execute(query: 'export contacts')

    expect(result).to include('Customer: How do I export contacts?')
    expect(result).not_to include('This message was deleted')
  end

  it 'pairs a past reply with the explicitly referenced customer message via in_reply_to' do
    first_question = create(:message, account: account, conversation: past_conversation, message_type: :incoming,
                                      content: 'Can I export my contacts to CSV?', created_at: 2.days.ago)
    create(:message, account: account, conversation: past_conversation, message_type: :incoming,
                     content: 'Also, what are your support hours?', created_at: 36.hours.ago)
    targeted_reply = create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent,
                                      content: 'Open Contacts and click Export CSV.',
                                      content_attributes: { in_reply_to: first_question.id }, created_at: 1.day.ago)
    stub_index(targeted_reply)

    result = tool.execute(query: 'export contacts')

    expect(result).to include('Customer: Can I export my contacts to CSV?')
    expect(result).not_to include('what are your support hours')
  end

  it 'falls back to timestamp and id order when in_reply_to points to an ineligible message' do
    other_conversation = create(:conversation, account: account, inbox: inbox)
    foreign_question = create(:message, account: account, conversation: other_conversation, message_type: :incoming,
                                        content: 'Foreign conversation question', created_at: 2.days.ago)
    shared_time = 30.hours.ago
    create(:message, account: account, conversation: past_conversation, message_type: :incoming,
                     content: 'Earlier question at same timestamp', created_at: shared_time)
    later_same_time = create(:message, account: account, conversation: past_conversation, message_type: :incoming,
                                       content: 'Later question at same timestamp', created_at: shared_time)
    reply.update!(content_attributes: { in_reply_to: foreign_question.id })
    stub_index(reply)

    result = tool.execute(query: 'export contacts')

    expect(result).to include("Customer: #{later_same_time.content}")
    expect(result).not_to include('Foreign conversation question', 'Earlier question at same timestamp')
  end

  it 'fetches subsequent index pages when custom-role visibility filters out the first page' do
    custom_role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
    account.account_users.find_by!(user: agent).update!(custom_role: custom_role)
    other_agent = create(:user, account: account, role: :agent)
    other_conversation = create(:conversation, account: account, inbox: inbox, assignee: other_agent)
    past_conversation.update!(assignee: agent)

    first_page_ids = Array.new(described_class::CANDIDATE_LIMIT) do
      create(:message, account: account, conversation: other_conversation, message_type: :outgoing, sender: other_agent,
                       content: 'Other agent reply about export.').id
    end
    allow(described_class).to receive(:candidate_message_ids).with('export contacts', where: anything, offset: 0).and_return(first_page_ids)
    allow(described_class).to receive(:candidate_message_ids)
      .with('export contacts', where: anything, offset: described_class::CANDIDATE_LIMIT)
      .and_return([reply.id])

    result = tool.execute(query: 'export contacts')

    expect(result).to include('Agent reply: Open Contacts and click Export.')
    expect(result).not_to include('Other agent reply')
  end

  it 'rejects malformed queries without searching' do
    stub_index(reply)

    expect(tool.execute(query: 'ab')).to include('between 3 and 200 characters')
    expect(tool.execute(query: { 'text' => 'export' })).to include('between 3 and 200 characters')
    expect(tool.execute).to include('between 3 and 200 characters')
    expect(described_class).not_to have_received(:candidate_message_ids)
  end

  it 'stops after the search limit for one draft' do
    stub_index(reply)

    described_class::MAX_SEARCHES.times { tool.execute(query: 'export contacts') }

    expect(tool.execute(query: 'export contacts')).to include('search limit')
    expect(described_class).to have_received(:candidate_message_ids).exactly(described_class::MAX_SEARCHES).times
  end

  it 'reports a search failure and lets the draft continue' do
    allow(described_class).to receive(:candidate_message_ids).and_raise(StandardError, 'index down')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect(tool.execute(query: 'export contacts')).to eq('Past replies are unavailable right now.')
    expect(tracker).to have_received(:capture_exception)
  end

  it 'does not fall back to the database when fallback_to_database is false' do
    allow(described_class).to receive(:candidate_message_ids).and_raise(Faraday::ConnectionFailed, 'opensearch down')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect(tool.execute(query: 'click export')).to eq('Past replies are unavailable right now.')
    expect(tracker).to have_received(:capture_exception)
  end

  it 'falls back to the database on index transport errors when fallback_to_database is true' do
    fallback_tool = described_class.new(account: account, user: agent, conversation: current_conversation,
                                        source: :index, fallback_to_database: true)
    allow(described_class).to receive(:candidate_message_ids).and_raise(Faraday::ConnectionFailed, 'opensearch down')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    result = fallback_tool.execute(query: 'click export')

    expect(result).to include('Agent reply: Open Contacts and click Export.')
    expect(tracker).to have_received(:capture_exception)
  end

  describe 'with the database source' do
    subject(:tool) { described_class.new(account: account, user: agent, conversation: current_conversation, source: :database) }

    it 'finds agent replies containing every search word, with the customer message they answered' do
      result = tool.execute(query: 'click export')

      expect(result).to include("<past_reply conversation=\"#{past_conversation.display_id}\"")
      expect(result).to include('Customer: How do I export contacts?')
      expect(result).to include('Agent reply: Open Contacts and click Export.')
    end

    it 'only returns replies the agent may read' do
      other_account = create(:account)
      create(:message, account: other_account, conversation: create(:conversation, account: other_account), message_type: :outgoing,
                       content: 'Other account: click export here.')
      hidden_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account))
      create(:message, account: account, conversation: hidden_conversation, message_type: :outgoing, sender: agent,
                       content: 'Hidden inbox: click export here.')
      create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent, private: true,
                       content: 'Private note: click export here.')
      create(:message, account: account, conversation: past_conversation, message_type: :outgoing,
                       sender: create(:agent_bot, account: account), content: 'Bot: click export here.')
      create(:message, account: account, conversation: current_conversation, message_type: :outgoing, sender: agent,
                       content: 'This conversation: click export here.')

      result = tool.execute(query: 'click export')

      expect(result).to include('Agent reply: Open Contacts and click Export.')
      expect(result).not_to include('Other account', 'Hidden inbox', 'Private note', 'Bot:', 'This conversation')
    end

    it 'finds the agent reply even when newer matches in inboxes they cannot open would fill every candidate place' do
      hidden_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account))
      (described_class::CANDIDATE_LIMIT + 1).times do
        create(:message, account: account, conversation: hidden_conversation, message_type: :outgoing, sender: agent,
                         content: 'Hidden inbox: click export here.')
      end

      expect(tool.execute(query: 'click export')).to include('Agent reply: Open Contacts and click Export.')
    end

    it 'excludes forwarded emails, campaign broadcasts and automation replies before limiting database candidates' do
      (described_class::CANDIDATE_LIMIT + 1).times do |i|
        attrs = case i % 3
                when 0
                  { content: 'Forwarded supplier note: click export here.', content_attributes: { forwarded_message_id: 123 } }
                when 1
                  { content: 'Hi Jane, campaign broadcast: click export here.', additional_attributes: { campaign_id: 42 } }
                else
                  { content: 'Automated notice: click export here.', content_attributes: { automation_rule_id: 7 } }
                end
        create(:message, account: account, conversation: past_conversation, message_type: :outgoing, sender: agent, **attrs)
      end

      result = tool.execute(query: 'click export')

      expect(result).to include('Agent reply: Open Contacts and click Export.')
      expect(result).not_to include('Forwarded supplier note', 'campaign broadcast', 'Automated notice')
    end

    it 'skips replies older than the search window' do
      reply.update!(created_at: (Limits.search_time_range_limit_days + 1).days.ago)

      expect(tool.execute(query: 'click export')).to eq('No past replies found for the given query')
    end

    it 'treats search syntax in the query as plain text' do
      expect(tool.execute(query: '%%% ___ export')).to include('Agent reply: Open Contacts and click Export.')
    end
  end
end
