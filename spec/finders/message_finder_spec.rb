require 'rails_helper'

describe MessageFinder do
  subject(:message_finder) { described_class.new(conversation, params) }

  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let!(:inbox) { create(:inbox, account: account) }
  let!(:contact) { create(:contact, email: nil) }
  let!(:conversation) do
    create(:conversation, account: account, inbox: inbox, assignee: user, contact: contact)
  end

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation)
    create(:message, message_type: 'activity', account: account, inbox: inbox, conversation: conversation)
    create(:message, message_type: 'activity', account: account, inbox: inbox, conversation: conversation)
    # this outgoing message creates 2 additional messages because of the email hook execution service
    create(:message, message_type: 'outgoing', account: account, inbox: inbox, conversation: conversation)
  end

  describe '#perform' do
    context 'with messages from several senders' do
      let(:params) { {} }
      let(:other_contact) { create(:contact, account: account) }
      let(:same_id_user) { create(:user, id: contact.id + 1_000_000, account: account) }
      let(:same_id_contact) { create(:contact, id: same_id_user.id, account: account) }

      it 'returns each message with its own sender and inbox' do
        other_inbox = create(:inbox, account: account)
        conversation.update!(contact: same_id_contact)
        from_other_contact = create(:message, account: account, inbox: other_inbox, conversation: conversation, sender: other_contact)
        from_user = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: 'outgoing', sender: same_id_user)
        from_contact = create(:message, account: account, inbox: inbox, conversation: conversation, sender: same_id_contact)

        result = message_finder.perform.index_by(&:id)

        expect(result[from_other_contact.id]).to have_attributes(sender: other_contact, inbox: other_inbox)
        expect(result[from_user.id].sender).to eq(same_id_user)
        expect(result[from_contact.id]).to have_attributes(sender: same_id_contact, inbox: inbox)
      end
    end

    context 'with messages created at the same time' do
      let(:params) { {} }
      let(:created_at) { 1.hour.from_now }
      let(:same_time_messages) do
        %w[outgoing incoming template incoming outgoing].map do |message_type|
          create(:message, message_type: message_type, account: account, inbox: inbox, conversation: conversation, created_at: created_at)
        end
      end
      let(:same_time_ids) { same_time_messages.map(&:id) }

      it 'returns the latest page in id order' do
        same_time_ids

        expect(message_finder.perform.map(&:id) & same_time_ids).to eq(same_time_ids)
      end

      it 'returns the page before a message in id order' do
        params[:before] = same_time_ids.last + 1

        expect(message_finder.perform.map(&:id) & same_time_ids).to eq(same_time_ids)
      end
    end

    context 'with filter_internal_messages false' do
      let(:params) { { filter_internal_messages: false } }

      it 'filter conversations by status' do
        result = message_finder.perform
        expect(result.count).to be 6
      end
    end

    context 'with filter_internal_messages true' do
      let(:params) { { filter_internal_messages: true } }

      it 'filter conversations by status' do
        result = message_finder.perform
        expect(result.count).to be 4
      end
    end

    context 'with before attribute' do
      let!(:outgoing) { create(:message, message_type: 'outgoing', account: account, inbox: inbox, conversation: conversation) }
      let(:params) { { before: outgoing.id } }

      it 'filter conversations by status' do
        result = message_finder.perform
        expect(result.count).to be 6
      end
    end

    context 'with a before attribute above the message id range' do
      let!(:max_id_message) do
        create(:message, id: described_class::MESSAGE_ID_MAX, account: account, inbox: inbox, conversation: conversation)
      end
      let(:params) { { before: 4_611_686_018_427_387_903 } }

      it 'includes the maximum valid message id without overflowing the database column' do
        expect(message_finder.perform).to include(max_id_message)
      end
    end

    context 'with after attribute' do
      let(:params) { { after: conversation.messages.first.id } }

      it 'filter conversations by status' do
        result = message_finder.perform
        expect(result.count).to be 5
        expect(result.first.id).to be conversation.messages.second.id
        expect(result.last.message_type).to eq 'outgoing'
      end
    end

    context 'with an after attribute above the message id range' do
      let(:params) { { after: 881_965_304_328 } }

      it 'returns no messages without overflowing the database column' do
        expect(message_finder.perform).to be_empty
      end
    end

    context 'with after and before attribute' do
      let(:params) do
        {
          after: conversation.messages.first.id,
          before: conversation.messages.last.id
        }
      end

      it 'filter conversations by status' do
        result = message_finder.perform
        expect(result.count).to be 5
        expect(result.last.id).to be conversation.messages[-2].id
      end
    end

    context 'with after and before attributes above the message id range' do
      let!(:max_id_message) do
        create(:message, id: described_class::MESSAGE_ID_MAX, account: account, inbox: inbox, conversation: conversation)
      end
      let(:params) do
        {
          after: 881_965_304_328,
          before: 4_611_686_018_427_387_903
        }
      end

      it 'returns no messages' do
        result = message_finder.perform

        expect(result).to be_empty
        expect(result).not_to include(max_id_message)
      end
    end
  end
end
