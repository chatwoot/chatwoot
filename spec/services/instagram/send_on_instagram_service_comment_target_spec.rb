require 'rails_helper'

describe Instagram::SendOnInstagramService do
  let!(:account) { create(:account) }
  let!(:channel) { create(:channel_instagram, account: account) }
  let!(:inbox) { create(:inbox, channel: channel, account: account, greeting_enabled: false) }
  let!(:contact) { create(:contact, account: account) }
  let!(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let!(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox,
                          additional_attributes: { type: 'instagram_comment', instagram_media_id: 'media-1' })
  end
  let(:api_response) { instance_double(HTTParty::Response, success?: true, parsed_response: { 'id' => 'reply-1' }) }

  before { allow(HTTParty).to receive(:post).and_return(api_response) }

  def incoming_comment(comment_id, attributes = {})
    create(:message, { account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                       source_id: comment_id, content: 'A public comment',
                       content_attributes: { type: 'instagram_comment', instagram_comment_id: comment_id,
                                             instagram_media_id: 'media-1' } }.merge(attributes))
  end

  def outgoing_reply(attributes = {})
    create(:message, { account: account, inbox: inbox, conversation: conversation,
                       message_type: :outgoing, content: 'A public reply' }.merge(attributes))
  end

  def deliver(message)
    described_class.new(message: message).perform
  end

  def expect_target(message, comment_id)
    expect(message.reload.content_attributes['instagram_comment_id']).to eq(comment_id)
    deliver(message)
    expect(HTTParty).to have_received(:post)
      .with("https://graph.instagram.com/v22.0/#{comment_id}/replies", hash_including(body: { message: message.outgoing_content }))
  end

  def expect_rejected(message)
    deliver(message)
    expect(message.reload.status).to eq('failed')
    expect(message.external_error).to be_present
    expect(HTTParty).not_to have_received(:post).with(a_string_ending_with('/replies'), anything)
    expect(HTTParty).not_to have_received(:post).with(a_string_ending_with('/messages'), anything)
  end

  describe 'binding a public reply before delivery' do
    it 'persists the only incoming comment as the reply target' do
      incoming_comment('comment-a')
      expect_target(outgoing_reply, 'comment-a')
    end

    it 'honors an explicit older comment after another comment has arrived' do
      older = incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)

      reply = outgoing_reply(content_attributes: { in_reply_to: older.id })

      expect_target(reply, 'comment-a')
      expect(reply.content_attributes['in_reply_to']).to eq(older.id)
    end

    it 'honors the external identifier of an older comment' do
      incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)

      expect_target(outgoing_reply(content_attributes: { in_reply_to_external_id: 'comment-a' }), 'comment-a')
    end

    it 'preserves the selected older comment through the API message builder' do
      older = incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)
      user = create(:user, account: account)
      params = ActionController::Parameters.new(content: 'A selected public reply', message_type: 'outgoing',
                                                content_attributes: { in_reply_to: older.id })

      reply = Messages::MessageBuilder.new(user, conversation, params).perform

      expect_target(reply, 'comment-a')
    end

    it 'preserves a bot or script selection passed to the message builder as a Hash' do
      older = incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)
      user = create(:user, account: account)
      params = { content: 'A selected public reply', message_type: 'outgoing', content_attributes: { in_reply_to: older.id } }

      reply = Messages::MessageBuilder.new(user, conversation, params).perform

      expect_target(reply, 'comment-a')
    end

    it 'preserves a selection in a Hash with string content attribute keys' do
      older = incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)
      user = create(:user, account: account)
      params = { content: 'A selected public reply', content_attributes: { 'in_reply_to' => older.id } }

      expect_target(Messages::MessageBuilder.new(user, conversation, params).perform, 'comment-a')
    end

    it 'derives the destination instead of trusting a supplied comment identifier' do
      older = incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)

      expect_target(outgoing_reply(content_attributes: { in_reply_to: older.id, instagram_comment_id: 'comment-b' }), 'comment-a')
    end

    it 'publishes a reply to a nested comment under its top-level comment' do
      incoming_comment('comment-a', created_at: 2.minutes.ago)
      nested = incoming_comment('comment-a1', content_attributes: { type: 'instagram_comment', instagram_comment_id: 'comment-a1',
                                                                    instagram_media_id: 'media-1', instagram_parent_comment_id: 'comment-a' })

      reply = outgoing_reply(content_attributes: { in_reply_to: nested.id })

      expect_target(reply, 'comment-a')
      expect(reply.content_attributes['in_reply_to']).to eq(nested.id)
      expect(reply.content_attributes['in_reply_to_external_id']).to eq('comment-a1')
    end

    it 'breaks equal creation timestamps by message identifier when no target is selected' do
      timestamp = 1.minute.ago
      incoming_comment('comment-a', created_at: timestamp)
      incoming_comment('comment-b', created_at: timestamp)

      expect_target(outgoing_reply, 'comment-b')
    end

    it 'keeps the bound target when another comment arrives before delivery' do
      incoming_comment('comment-a')
      reply = outgoing_reply
      incoming_comment('comment-b', created_at: reply.created_at + 1.second)

      expect_target(reply, 'comment-a')
    end

    it 'uses the newest prior comment when there is no explicit selection' do
      incoming_comment('comment-a', created_at: 2.minutes.ago)
      incoming_comment('comment-b', created_at: 1.minute.ago)

      expect_target(outgoing_reply, 'comment-b')
    end

    it 'does not fall back to an older comment when the latest incoming message is a DM' do
      incoming_comment('comment-a', created_at: 2.seconds.ago)
      incoming_comment('dm-message', created_at: 1.second.ago,
                                     content_attributes: { in_reply_to_external_id: 'parent-dm' })

      expect_rejected(outgoing_reply)
    end

    it 'honors an explicitly selected comment when a later DM exists in a legacy mixed conversation' do
      comment = incoming_comment('comment-a', created_at: 2.seconds.ago)
      incoming_comment('dm-message', created_at: 1.second.ago,
                                     content_attributes: { in_reply_to_external_id: 'parent-dm' })

      expect_target(outgoing_reply(content_attributes: { in_reply_to: comment.id }), 'comment-a')
    end

    it 'fails an explicit missing target without falling back to an available comment' do
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: -1 }))
    end

    it 'does not coerce a malformed internal identifier to an existing comment' do
      target = incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: "#{target.id}invalid" }))
    end

    [[], {}, false].each do |invalid_id|
      it "rejects an invalid identifier type without falling back: #{invalid_id.inspect}" do
        incoming_comment('comment-a')

        expect_rejected(outgoing_reply(content_attributes: { in_reply_to: invalid_id }))
      end
    end

    it 'fails an unknown external target without falling back' do
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to_external_id: 'missing-comment' }))
    end

    it 'does not replace an invalid internal selection with a valid external selection' do
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: -1, in_reply_to_external_id: 'comment-a' }))
    end

    it 'rejects a target from a different conversation in the same inbox' do
      other_conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
      foreign = incoming_comment('foreign-comment', conversation: other_conversation)
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: foreign.id }))
    end

    it 'rejects a target from another inbox' do
      other_channel = create(:channel_instagram, account: account)
      other_inbox = create(:inbox, channel: other_channel, account: account)
      other_contact_inbox = create(:contact_inbox, contact: contact, inbox: other_inbox)
      other_conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact,
                                                 contact_inbox: other_contact_inbox)
      foreign = incoming_comment('foreign-comment', inbox: other_inbox, conversation: other_conversation)
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to_external_id: foreign.source_id }))
    end

    it 'rejects a private note selected as a comment' do
      note = incoming_comment('private-comment', private: true)
      incoming_comment('comment-a')

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: note.id }))
    end

    it 'rejects a comment belonging to a different media' do
      target = incoming_comment('comment-a', content_attributes: { type: 'instagram_comment',
                                                                   instagram_comment_id: 'comment-a', instagram_media_id: 'media-2' })

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: target.id }))
    end

    it 'rejects an incoming message without a comment identifier' do
      target = incoming_comment('comment-a', content_attributes: { type: 'instagram_comment', instagram_media_id: 'media-1' })

      expect_rejected(outgoing_reply(content_attributes: { in_reply_to: target.id }))
    end

    it 'does not change the bound comment when the reply content is edited' do
      incoming_comment('comment-a')
      reply = outgoing_reply
      incoming_comment('comment-b')
      reply.update!(content: 'An edited public reply')

      expect_target(reply, 'comment-a')
    end

    it 'does not publish a second reply when delivery runs again after success' do
      incoming_comment('comment-a')
      reply = outgoing_reply

      deliver(reply)
      deliver(reply.reload)

      expect(reply.reload.source_id).to eq('reply-1')
      expect(HTTParty).to have_received(:post).once
    end

    it 'fails when no incoming comment exists' do
      expect_rejected(outgoing_reply)
    end

    it 'fails legacy messages with no bound target instead of guessing during delivery' do
      incoming_comment('comment-a')
      reply = outgoing_reply
      # Simulate a legacy message without invoking target-binding callbacks.
      reply.update_columns(content_attributes: {}) # rubocop:disable Rails/SkipsModelValidations

      expect_rejected(reply.reload)
    end

    it 'rejects a corrupted bound comment identifier' do
      incoming_comment('comment-a')
      reply = outgoing_reply
      # Corrupt persisted metadata without invoking target-binding callbacks.
      reply.update_columns(content_attributes: reply.content_attributes.merge('instagram_comment_id' => 'unknown-comment')) # rubocop:disable Rails/SkipsModelValidations

      expect_rejected(reply.reload)
    end
  end

  describe 'public reply delivery failures' do
    before { incoming_comment('comment-a') }

    it 'records an API error on the outgoing message' do
      response = instance_double(HTTParty::Response, success?: false,
                                                     parsed_response: { 'error' => { 'message' => 'Invalid comment', 'code' => 100 } })
      allow(HTTParty).to receive(:post).and_return(response)
      reply = outgoing_reply

      deliver(reply)

      expect(reply.reload.status).to eq('failed')
      expect(reply.external_error).to eq('100 - Invalid comment')
      expect(reply.source_id).to be_blank
    end

    [nil, [], 'invalid response', {}, { 'id' => '' }, { 'error' => [] }, { 'error' => 'invalid error' }].each do |payload|
      it "fails an invalid successful response: #{payload.inspect}" do
        allow(HTTParty).to receive(:post).and_return(instance_double(HTTParty::Response, success?: true, parsed_response: payload))
        reply = outgoing_reply

        deliver(reply)

        expect(reply.reload.status).to eq('failed')
        expect(reply.external_error).to eq('Instagram Comments API returned an invalid response.')
        expect(reply.source_id).to be_blank
      end
    end

    it 'records a timeout without sending another request or exposing its exception text' do
      allow(HTTParty).to receive(:post).and_raise(Net::ReadTimeout, 'sensitive access_token=do-not-expose')
      reply = outgoing_reply

      expect { deliver(reply) }.not_to raise_error

      expect(reply.reload.status).to eq('failed')
      expect(reply.external_error).to be_present
      expect(reply.external_error).not_to include('do-not-expose')
      expect(HTTParty).to have_received(:post).once
    end

    {
      'an agent bot' => -> { outgoing_reply(sender: create(:agent_bot)) },
      'an automation' => -> { create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation, content: 'Auto reply') }
    }.each do |sender_description, build_reply|
      it "does not publish a public reply sent by #{sender_description}" do
        allow(HTTParty).to receive(:post)
        incoming_comment('comment-a')
        reply = instance_exec(&build_reply)

        deliver(reply)

        expect(HTTParty).not_to have_received(:post)
        expect(reply.reload.status).to eq('failed')
        expect(reply.external_error).to eq(I18n.t('errors.instagram.comment_reply.sender_not_allowed'))
      end
    end

    context 'when bots are allowed to reply to comments' do
      around { |example| with_instagram_comment_bot_replies_enabled(&example) }

      it 'publishes a public reply sent by an agent bot' do
        api_response = instance_double(HTTParty::Response, success?: true, parsed_response: { 'id' => 'bot-public-reply' })
        allow(HTTParty).to receive(:post).and_return(api_response)
        incoming_comment('comment-a')
        reply = outgoing_reply(sender: create(:agent_bot))

        deliver(reply)

        expect(reply.reload.source_id).to eq('bot-public-reply')
      end

      it 'still does not publish automated messages without a sender' do
        allow(HTTParty).to receive(:post)
        incoming_comment('comment-a')
        reply = create(:message, :bot_message, account: account, inbox: inbox, conversation: conversation, content: 'Auto reply')

        deliver(reply)

        expect(HTTParty).not_to have_received(:post)
        expect(reply.reload.external_error).to eq(I18n.t('errors.instagram.comment_reply.sender_not_allowed'))
      end
    end

    [EOFError, Net::HTTPBadResponse].each do |error_class|
      it "marks the reply unconfirmed when the connection fails with #{error_class}" do
        allow(HTTParty).to receive(:post).and_raise(error_class)
        reply = outgoing_reply

        expect { deliver(reply) }.not_to raise_error

        expect(reply.reload.status).to eq('failed')
        expect(reply.external_error).to eq(I18n.t('errors.instagram.comment_reply.unconfirmed'))
        expect(reply.source_id).to be_blank
      end
    end
  end

  describe 'direct-message isolation' do
    it 'keeps ordinary Instagram replies on the messaging endpoint' do
      conversation.update!(additional_attributes: {})
      response = instance_double(HTTParty::Response, success?: true, parsed_response: { 'message_id' => 'dm-1' })
      allow(HTTParty).to receive(:post).and_return(response)
      reply = outgoing_reply

      deliver(reply)

      expect(reply.reload.source_id).to eq('dm-1')
      expect(reply.content_attributes['instagram_comment_id']).to be_blank
      expect(HTTParty).to have_received(:post).with(a_string_ending_with('/messages'), anything)
      expect(HTTParty).not_to have_received(:post).with(a_string_ending_with('/replies'), anything)
    end
  end
end
