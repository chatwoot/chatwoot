require 'rails_helper'

# Covers the Instagram comment-reply path of Instagram::SendOnInstagramService.
# Direct-message replies are covered in send_on_instagram_service_spec.rb.
describe Instagram::SendOnInstagramService do
  let!(:account) { create(:account) }
  let!(:channel) { create(:channel_instagram, account: account, instagram_id: 'connected-ig-account-id') }
  let!(:inbox) { create(:inbox, channel: channel, account: account, greeting_enabled: false) }
  let!(:contact) { create(:contact, account: account) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let!(:conversation) do
    create(:conversation, contact: contact, inbox: inbox, contact_inbox: contact_inbox,
                          additional_attributes: { 'type' => 'instagram_comment', 'instagram_media_id' => 'media-1' })
  end

  before do
    # The incoming comment we are replying to.
    create(:message, message_type: 'incoming', inbox: inbox, account: account, conversation: conversation,
                     source_id: 'comment-1',
                     content_attributes: { 'type' => 'instagram_comment', 'instagram_comment_id' => 'comment-1',
                                           'instagram_media_id' => 'media-1' })
  end

  describe '#perform on a comment conversation' do
    it 'replies publicly to the latest comment via the Comments API' do
      reply_response = instance_double(
        HTTParty::Response,
        :success? => true,
        :parsed_response => { 'id' => 'reply-comment-id' }
      )
      allow(HTTParty).to receive(:post).and_return(reply_response)

      outgoing = create(:message, message_type: 'outgoing', content: 'Obrigado pelo comentário!',
                                  inbox: inbox, account: account, conversation: conversation)
      described_class.new(message: outgoing).perform

      expect(HTTParty).to have_received(:post)
        .with('https://graph.instagram.com/v22.0/comment-1/replies', hash_including(:body))
      expect(outgoing.reload.source_id).to eq 'reply-comment-id'
    end

    it 'marks the message as failed when the Comments API returns an error' do
      error_body = { 'error' => { 'message' => 'Invalid comment', 'code' => 100 } }
      error_response = instance_double(
        HTTParty::Response,
        :success? => false,
        :parsed_response => error_body
      )
      allow(HTTParty).to receive(:post).and_return(error_response)

      outgoing = create(:message, message_type: 'outgoing', content: 'Obrigado!',
                                  inbox: inbox, account: account, conversation: conversation)
      described_class.new(message: outgoing).perform

      expect(outgoing.reload.status).to eq 'failed'
    end

    it 'marks an attachment-only reply (blank content) as failed without calling the API' do
      allow(HTTParty).to receive(:post)

      outgoing = create(:message, message_type: 'outgoing', content: nil,
                                  inbox: inbox, account: account, conversation: conversation)
      described_class.new(message: outgoing).perform

      expect(HTTParty).not_to have_received(:post)
      expect(outgoing.reload.status).to eq 'failed'
    end

    it 'fails a reply with text and attachments instead of publishing the text and dropping the files' do
      allow(HTTParty).to receive(:post)

      outgoing = build(:message, message_type: 'outgoing', content: 'Veja a foto',
                                 inbox: inbox, account: account, conversation: conversation)
      attachment = outgoing.attachments.new(file_type: :image, account_id: account.id)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      outgoing.save!
      described_class.new(message: outgoing).perform

      expect(HTTParty).not_to have_received(:post)
      expect(outgoing.reload.status).to eq 'failed'
      expect(outgoing.external_error).to include('text only')
    end

    it 'publishes through the Facebook Graph host for Unified Login inboxes' do
      channel.update_columns(auth_type: 'unified_login', expires_at: nil) # rubocop:disable Rails/SkipsModelValidations
      reply_response = instance_double(HTTParty::Response, :success? => true, :parsed_response => { 'id' => 'reply-id' })
      allow(HTTParty).to receive(:post).and_return(reply_response)

      outgoing = create(:message, message_type: 'outgoing', content: 'Obrigado!',
                                  inbox: inbox, account: account, conversation: conversation)
      described_class.new(message: outgoing.reload).perform

      expect(HTTParty).to have_received(:post).with('https://graph.facebook.com/v22.0/comment-1/replies', hash_including(:body))
    end

    it 'replies to the latest comment that existed when composed, ignoring older and newer ones' do
      reply_response = instance_double(HTTParty::Response, :success? => true, :parsed_response => { 'id' => 'reply-id' })
      allow(HTTParty).to receive(:post).and_return(reply_response)

      # An older comment in the same grouped conversation (must not win over comment-1).
      create(:message, message_type: 'incoming', inbox: inbox, account: account, conversation: conversation,
                       source_id: 'comment-0', created_at: 2.minutes.ago,
                       content_attributes: { 'type' => 'instagram_comment', 'instagram_comment_id' => 'comment-0',
                                             'instagram_media_id' => 'media-1' })

      outgoing = create(:message, message_type: 'outgoing', content: 'Resposta',
                                  inbox: inbox, account: account, conversation: conversation)
      # A newer comment arrives while the reply sits in the SendReplyJob queue.
      create(:message, message_type: 'incoming', inbox: inbox, account: account, conversation: conversation,
                       source_id: 'comment-2', created_at: outgoing.created_at + 1.minute,
                       content_attributes: { 'type' => 'instagram_comment', 'instagram_comment_id' => 'comment-2',
                                             'instagram_media_id' => 'media-1' })

      described_class.new(message: outgoing).perform

      expect(HTTParty).to have_received(:post).with('https://graph.instagram.com/v22.0/comment-1/replies', hash_including(:body))
    end
  end
end
