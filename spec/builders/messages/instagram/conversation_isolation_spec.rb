require 'rails_helper'

# Keep this focused regression suite at the path used by the isolated test runner.
describe Messages::Instagram::MessageBuilder do # rubocop:disable RSpec/SpecFilePathFormat
  let!(:account) { create(:account) }
  let!(:channel) { create(:channel_instagram, account: account) }
  let!(:inbox) { create(:inbox, channel: channel, account: account, greeting_enabled: false) }
  let!(:contact) { create(:contact, account: account) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: 'commenter-1') }

  def ingest_comment(comment_id = 'comment-1')
    payload = { id: comment_id, from: { id: contact_inbox.source_id, username: 'commenter' },
                media: { id: 'media-1' }, text: 'A public comment' }
    Messages::Instagram::CommentBuilder.new(payload, inbox).perform
    inbox.messages.find_by!(source_id: comment_id)
  end

  def ingest_dm(message_id = 'dm-1')
    payload = { sender: { id: contact_inbox.source_id }, recipient: { id: channel.instagram_id },
                message: { mid: message_id, text: 'A private message' } }.with_indifferent_access
    described_class.new(payload, inbox).perform
    inbox.messages.find_by!(source_id: message_id)
  end

  def create_dm_conversation(status: :open, additional_attributes: {})
    create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox,
                          status: status, additional_attributes: additional_attributes)
  end

  conversation_statuses = [:open, :resolved].freeze

  [true, false].each do |single_conversation|
    context "with lock_to_single_conversation=#{single_conversation}" do
      before { inbox.update!(lock_to_single_conversation: single_conversation) }

      conversation_statuses.each do |existing_status|
        context "with an existing #{existing_status} conversation" do
          it 'keeps a DM arriving after a public comment in a separate conversation' do
            comment = ingest_comment
            comment.conversation.update!(status: existing_status)

            dm = ingest_dm

            expect(dm.conversation_id).not_to eq(comment.conversation_id)
            expect(dm.conversation.contact_id).to eq(contact.id)
            expect(dm.conversation.inbox_id).to eq(inbox.id)
            expect(dm.conversation.additional_attributes['type']).not_to eq('instagram_comment')
            expect(comment.conversation.reload.status).to eq(existing_status.to_s)
            expect(inbox.conversations.count).to eq(2)
          end

          it 'keeps a public comment arriving after a DM in a separate conversation' do
            dm = ingest_dm
            dm.conversation.update!(status: existing_status)

            comment = ingest_comment

            expect(comment.conversation_id).not_to eq(dm.conversation_id)
            expect(comment.conversation.contact_id).to eq(contact.id)
            expect(comment.conversation.inbox_id).to eq(inbox.id)
            expect(comment.conversation.additional_attributes['type']).to eq('instagram_comment')
            expect(dm.conversation.reload.status).to eq(existing_status.to_s)
            expect(inbox.conversations.count).to eq(2)
          end

          it 'preserves the configured reuse policy for an ordinary DM conversation' do
            previous = create_dm_conversation(status: existing_status)

            dm = ingest_dm

            if single_conversation || existing_status == :open
              expect(dm.conversation_id).to eq(previous.id)
              expect(inbox.conversations.count).to eq(1)
            else
              expect(dm.conversation_id).not_to eq(previous.id)
              expect(inbox.conversations.count).to eq(2)
            end
          end

          it 'sends a reply to the ingested DM through the private messaging endpoint' do
            comment = ingest_comment
            comment.conversation.update!(status: existing_status)
            dm = ingest_dm
            reply = create(:message, account: account, inbox: inbox, conversation: dm.conversation,
                                     message_type: :outgoing, content: 'A private reply')
            response = instance_double(HTTParty::Response, success?: true, parsed_response: { 'message_id' => 'outgoing-dm-1' })
            allow(HTTParty).to receive(:post).and_return(response)

            Instagram::SendOnInstagramService.new(message: reply).perform

            expect(reply.reload.source_id).to eq('outgoing-dm-1')
            expect(reply.content_attributes['instagram_comment_id']).to be_blank
            expect(HTTParty).to have_received(:post)
              .with(a_string_ending_with('/messages'), hash_including(body: hash_including(recipient: { id: contact_inbox.source_id })))
            expect(HTTParty).not_to have_received(:post).with(a_string_ending_with('/replies'), anything)
          end
        end
      end

      it 'reuses an eligible DM conversation even when a newer comment conversation exists' do
        previous = create_dm_conversation
        # Set historical ordering without running conversation callbacks.
        previous.update_columns(created_at: 2.minutes.ago) # rubocop:disable Rails/SkipsModelValidations
        comment = ingest_comment

        dm = ingest_dm

        expect(dm.conversation_id).to eq(previous.id)
        expect(dm.conversation_id).not_to eq(comment.conversation_id)
        expect(inbox.conversations.count).to eq(2)
      end

      it 'preserves legacy conversations with no type attribute' do
        previous = create_dm_conversation(additional_attributes: { legacy: true })

        expect(ingest_dm.conversation_id).to eq(previous.id)
      end

      it 'preserves conversations whose type attribute is null' do
        previous = create_dm_conversation(additional_attributes: { type: nil })

        expect(ingest_dm.conversation_id).to eq(previous.id)
      end

      it 'keeps a SQL NULL attributes value eligible in the DM conversation scope' do
        previous = create_dm_conversation
        # Preserve a legacy SQL NULL fixture without model normalization.
        previous.update_columns(additional_attributes: nil) # rubocop:disable Rails/SkipsModelValidations
        payload = { sender: { id: contact_inbox.source_id } }.with_indifferent_access

        scope = described_class.new(payload, inbox).send(:find_conversation_scope)

        expect(scope.pluck(:id)).to include(previous.id)
      end
    end
  end
end
