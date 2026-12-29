require 'rails_helper'

describe Messages::Instagram::MessageBuilder do
  subject(:instagram_direct_message_builder) { described_class }

  before do
    stub_request(:post, /graph\.instagram\.com/)
    stub_request(:get, 'https://www.example.com/test.jpeg')
      .to_return(status: 200, body: '', headers: {})
  end

  let!(:account) { create(:account) }
  let!(:instagram_channel) { create(:channel_instagram, account: account, instagram_id: 'chatwoot-app-user-id-1') }
  let!(:instagram_inbox) { instagram_channel.inbox.tap { |inbox| inbox.update!(greeting_enabled: false) } }
  let!(:dm_params) { build(:instagram_message_create_event).with_indifferent_access }
  let!(:story_mention_params) { build(:instagram_story_mention_event).with_indifferent_access }
  let!(:shared_reel_params) { build(:instagram_shared_reel_event).with_indifferent_access }
  let!(:instagram_story_reply_event) { build(:instagram_story_reply_event).with_indifferent_access }
  let!(:instagram_message_reply_event) { build(:instagram_message_reply_event).with_indifferent_access }

  context 'when downloading media for an existing conversation' do
    # The second connection needs to see the conversation before the builder starts.
    self.use_transactional_tests = false

    let(:conversation) { create(:conversation, account: account, inbox: instagram_inbox) }
    let(:other_connection) { Conversation.connection_pool.checkout }

    after do
      Conversation.connection_pool.checkin(other_connection)
      perform_enqueued_jobs(only: [ActiveRecord::DestroyAssociationAsyncJob, ActiveStorage::PurgeJob]) do
        account.conversations.destroy_all
        account.contacts.destroy_all
        account.inboxes.destroy_all
        account.destroy!
      end
      # The builder creates this config on first load; without a transaction it would leak into later specs.
      InstallationConfig.where(name: 'INSTAGRAM_API_VERSION').destroy_all
      GlobalConfig.invalidate_cache('INSTAGRAM_API_VERSION')
    end

    it 'allows another writer to lock the conversation during the download' do
      messaging = dm_params[:entry][0][:messaging][0]
      messaging[:sender][:id] = conversation.contact_inbox.source_id
      url = 'https://www.example.com/photo.png'
      messaging[:message][:attachments] = [{ type: 'image', payload: { url: url } }]

      lockable_id = nil
      stub_request(:get, url).to_return do
        query = Conversation.where(id: conversation.id).select(:id).lock('FOR NO KEY UPDATE SKIP LOCKED')
        lockable_id = other_connection.select_value(query.arel)
        { body: Rails.root.join('spec/assets/sample.png').binread, headers: { 'Content-Type' => 'image/png' } }
      end

      described_class.new(messaging, instagram_inbox).perform

      expect(lockable_id).to eq(conversation.id)
      message = conversation.messages.find_by!(source_id: messaging[:message][:mid])
      expect(message.attachments.sole.file).to be_attached
      expect(conversation.reload.last_message_at).to eq(message.created_at)
    end
  end

  describe '#perform' do
    before do
      instagram_channel.update(access_token: 'valid_instagram_token')

      stub_request(:get, %r{https://graph\.instagram\.com/.*?/Sender-id-.*?\?.*})
        .to_return(
          status: 200,
          body: proc { |request|
            sender_id = request.uri.path.split('/').last.split('?').first
            {
              name: 'Jane',
              username: 'some_user_name',
              profile_pic: 'https://chatwoot-assets.local/sample.png',
              id: sender_id,
              follower_count: 100,
              is_user_follow_business: true,
              is_business_follow_user: true,
              is_verified_user: false
            }.to_json
          },
          headers: { 'Content-Type' => 'application/json' }
        )
    end

    it 'creates contact and message for the instagram direct inbox' do
      messaging = dm_params[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      described_class.new(messaging, instagram_inbox).perform

      instagram_inbox.reload

      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 1

      message = instagram_inbox.messages.first
      expect(message.content).to eq('This is the first message from the customer')
    end

    it 'discard echo message already sent by chatwoot' do
      messaging = dm_params[:entry][0]['messaging'][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      conversation = create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id, contact_id: contact.id)
      create(:message, account_id: account.id, inbox_id: instagram_inbox.id, conversation_id: conversation.id, message_type: 'outgoing',
                       source_id: 'message-id-1')

      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 1

      messaging[:message][:mid] = 'message-id-1' # Set same source_id as the existing message
      described_class.new(messaging, instagram_inbox, outgoing_echo: true).perform

      instagram_inbox.reload

      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 1
    end

    it 'discards duplicate messages from webhook events with the same message_id' do
      messaging = dm_params[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      described_class.new(messaging, instagram_inbox).perform

      initial_message_count = instagram_inbox.messages.count
      expect(initial_message_count).to be 1

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.messages.count).to eq initial_message_count
    end

    context 'with Unified Login echo IDs' do
      let(:ids) { JSON.parse(Rails.root.join('spec/fixtures/instagram/unified_login_message_ids.json').read) }
      let(:messaging) { dm_params[:entry][0][:messaging][0] }
      let(:contact) { create_instagram_contact_for_sender(messaging[:sender][:id], instagram_inbox) }
      let(:conversation) { create(:conversation, account: account, inbox: instagram_inbox, contact: contact) }
      let!(:outgoing) do
        create(:message, account: account, inbox: instagram_inbox, conversation: conversation,
                         message_type: :outgoing, content: 'Repeated reply', source_id: ids.fetch('first_send'))
      end

      before do
        instagram_channel.update!(auth_type: 'unified_login', expires_at: nil)
      end

      def echo_for(source_id)
        {
          sender: { id: instagram_channel.instagram_id }, recipient: { id: contact.contact_inboxes.find_by!(inbox: instagram_inbox).source_id },
          message: { mid: source_id, text: 'Repeated reply', is_echo: true }
        }.with_indifferent_access
      end

      it 'discards an echo with a different encoding and preserves the send API ID' do
        echo = echo_for(ids.fetch('first_echo'))
        expect { 2.times { described_class.new(echo, instagram_inbox, outgoing_echo: true).perform } }
          .not_to change(instagram_inbox.messages, :count)
        expect(outgoing.reload.source_id).to eq(ids.fetch('first_send'))
      end

      it 'keeps two identical replies while discarding both echoes' do
        create(:message, account: account, inbox: instagram_inbox, conversation: conversation,
                         message_type: :outgoing, content: outgoing.content, source_id: ids.fetch('second_send'))
        expect do
          [ids.fetch('first_echo'), ids.fetch('second_echo')].each do |source_id|
            described_class.new(echo_for(source_id), instagram_inbox, outgoing_echo: true).perform
          end
        end.not_to change(instagram_inbox.messages, :count)
        expect(conversation.messages.outgoing.count).to eq(2)
      end

      it 'keeps a message sent outside Chatwoot even if its text is identical' do
        expect do
          described_class.new(echo_for(ids.fetch('second_echo')), instagram_inbox, outgoing_echo: true).perform
        end.to change(instagram_inbox.messages, :count).by(1)
        expect(conversation.messages.last.content_attributes['external_echo']).to be(true)
      end

      it 'discards an attachment echo before downloading its media' do
        echo = echo_for(ids.fetch('first_echo'))
        echo[:message].delete(:text)
        echo[:message][:attachments] = [{ type: 'image', payload: { url: 'https://www.example.com/test.jpeg' } }]
        expect { described_class.new(echo, instagram_inbox, outgoing_echo: true).perform }
          .not_to change(instagram_inbox.messages, :count)
        expect(a_request(:get, 'https://www.example.com/test.jpeg')).not_to have_been_made
      end

      it 'links an incoming quoted reply to the original outgoing message' do
        messaging[:message][:reply_to] = { mid: ids.fetch('first_echo') }
        described_class.new(messaging, instagram_inbox).perform

        reply = conversation.messages.last
        expect(reply.content_attributes['in_reply_to']).to eq(outgoing.id)
        expect(reply.content_attributes['in_reply_to_external_id']).to eq(outgoing.source_id)
      end
    end

    it 'creates message for shared reel' do
      messaging = shared_reel_params[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      described_class.new(messaging, instagram_inbox).perform

      message = instagram_inbox.messages.first
      expect(message.attachments.first.file_type).to eq('ig_reel')
      expect(message.attachments.first.external_url).to eq(
        shared_reel_params[:entry][0]['messaging'][0]['message']['attachments'][0]['payload']['url']
      )
    end

    context 'when the shared media comes from the Instagram CDN' do
      def share_media(sender_id, asset_id, signature)
        messaging = build(:instagram_shared_reel_event).with_indifferent_access[:entry][0]['messaging'][0]
        messaging['sender']['id'] = sender_id
        messaging['message']['mid'] = "mid-#{sender_id}"
        url = "https://lookaside.fbsbx.com/ig_messaging_cdn/?asset_id=#{asset_id}&signature=#{signature}"
        messaging['message']['attachments'][0]['payload']['url'] = url
        create_instagram_contact_for_sender(sender_id, instagram_inbox)
        described_class.new(messaging, instagram_inbox).perform
        Message.find_by!(source_id: "mid-#{sender_id}").attachments.first
      end

      let!(:cdn_request) do
        stub_request(:get, %r{https://lookaside\.fbsbx\.com/ig_messaging_cdn/})
          .to_return(status: 200, body: 'video', headers: { 'Content-Type' => 'video/mp4' })
      end

      it 'stores the same media once for every contact that shares it' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        second = share_media('Sender-id-2', '18361831903241223', 'two')

        expect(second.file.blob).to eq(first.file.blob)
        expect(second.file.download).to eq('video')
        expect(cdn_request).to have_been_requested.once
      end

      it 'stores different media separately' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        second = share_media('Sender-id-2', '18062006164610127', 'two')

        expect(second.file.blob).not_to eq(first.file.blob)
      end

      it 'does not share the media between accounts' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        other_account = create(:account)
        other_inbox = create(:inbox, account: other_account, channel: create(:channel_instagram, account: other_account), greeting_enabled: false)
        messaging = { sender: { id: 'Sender-id-3' }, recipient: { id: 'other' }, timestamp: 1,
                      message: { mid: 'mid-3', attachments: [{ type: 'ig_reel', payload: { url: first.external_url } }] } }.with_indifferent_access
        create_instagram_contact_for_sender('Sender-id-3', other_inbox)
        described_class.new(messaging, other_inbox).perform

        expect(Message.find_by!(source_id: 'mid-3').attachments.first.file.blob).not_to eq(first.file.blob)
      end

      it 'downloads the media again when the stored file is gone' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        first.file.blob.service.delete(first.file.blob.key)

        second = share_media('Sender-id-2', '18361831903241223', 'two')

        expect(second.file.blob).not_to eq(first.file.blob)
        expect(second.file.download).to eq('video')
      end

      it 'downloads the media again after its last message is deleted' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        first_key = first.file.blob.key
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { first.message.destroy! }

        second = share_media('Sender-id-2', '18361831903241223', 'two')

        expect(second.file.blob.key).not_to eq(first_key)
        expect(second.file.download).to eq('video')
      end

      it 'leaves no stored file behind when another attachment of the message fails' do
        messaging = build(:instagram_shared_reel_event).with_indifferent_access[:entry][0]['messaging'][0]
        shared = { type: 'ig_reel', payload: { url: 'https://lookaside.fbsbx.com/ig_messaging_cdn/?asset_id=18361831903241223' } }
        broken = { type: 'image', payload: { url: 'https://www.example.com/broken.jpeg' } }
        messaging['message']['attachments'] = [shared, broken].map(&:with_indifferent_access)
        create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
        stub_request(:get, 'https://www.example.com/broken.jpeg').to_return(status: 404)
        allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original

        described_class.new(messaging, instagram_inbox).perform

        expect(instagram_inbox.messages.count).to eq(0)
        expect(ActiveStorage::Blob.service).not_to have_received(:upload)
        expect(share_media('Sender-id-2', '18361831903241223', 'two').file.download).to eq('video')
      end

      it 'keeps the file while another message still uses it' do
        first = share_media('Sender-id-1', '18361831903241223', 'one')
        second = share_media('Sender-id-2', '18361831903241223', 'two')

        perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { first.message.destroy! }
        expect(second.reload.file.download).to eq('video')

        blob = second.file.blob
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { second.message.destroy! }
        expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
        expect(blob.service.exist?(blob.key)).to be(false)
      end
    end

    it 'creates message with story id' do
      messaging = instagram_story_reply_event[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      story_url = messaging['message']['reply_to']['story']['url']

      stub_request(:get, story_url)
        .to_return(status: 200, body: 'image_data', headers: { 'Content-Type' => 'image/png' })

      described_class.new(messaging, instagram_inbox).perform

      message = instagram_inbox.messages.first

      expect(message.content).to eq('This is the story reply')
      expect(message.content_attributes[:story_sender]).to eq(instagram_inbox.channel.instagram_id)
      expect(message.content_attributes[:story_id]).to eq('chatwoot-app-user-id-1')
      expect(message.content_attributes[:image_type]).to eq('ig_story_reply')
      expect(message.attachments.first.file_type).to eq('ig_story')
      expect(message.attachments.first.external_url).to eq(story_url)
    end

    it 'creates message with reply to mid' do
      # Create first message to ensure reply to is valid
      first_messaging = dm_params[:entry][0]['messaging'][0]
      sender_id = first_messaging['sender']['id']
      create_instagram_contact_for_sender(sender_id, instagram_inbox)
      described_class.new(first_messaging, instagram_inbox).perform

      # Create second message with reply to mid, using same sender_id
      messaging = instagram_message_reply_event[:entry][0]['messaging'][0]
      messaging['sender']['id'] = sender_id
      described_class.new(messaging, instagram_inbox).perform

      first_message = instagram_inbox.messages.first
      reply_message = instagram_inbox.messages.last

      expect(reply_message.content).to eq('This is message with replyto mid')
      expect(reply_message.content_attributes[:in_reply_to_external_id]).to eq(first_message.source_id)
    end

    it 'handles deleted story' do
      messaging = story_mention_params[:entry][0][:messaging][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      story_source_id = messaging['message']['mid']

      stub_request(:get, %r{https://graph\.instagram\.com/.*?/#{story_source_id}\?.*})
        .to_return(status: 404, body: { error: { message: 'Story not found', code: 1_609_005 } }.to_json)

      described_class.new(messaging, instagram_inbox).perform

      message = instagram_inbox.messages.first

      expect(message.content).to eq('This story is no longer available.')
      expect(message.attachments.count).to eq(0)
    end

    it 'does not create message for unsupported file type' do
      messaging = story_mention_params[:entry][0][:messaging][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id, contact_id: contact.id)

      # try to create a message with unsupported file type
      messaging['message']['attachments'][0]['type'] = 'unsupported_type'

      described_class.new(messaging, instagram_inbox, outgoing_echo: false).perform

      # Conversation should exist but no new message should be created
      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 0
    end

    it 'does not create message if the message is already exists' do
      messaging = dm_params[:entry][0]['messaging'][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      conversation = create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id, contact_id: contact.id)
      create(:message, account_id: account.id, inbox_id: instagram_inbox.id, conversation_id: conversation.id, message_type: 'outgoing',
                       source_id: 'message-id-1')

      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 1

      messaging = dm_params[:entry][0]['messaging'][0]
      messaging[:message][:mid] = 'message-id-1' # Set same source_id as the existing message
      described_class.new(messaging, instagram_inbox, outgoing_echo: false).perform

      expect(instagram_inbox.conversations.count).to be 1
      expect(instagram_inbox.messages.count).to be 1
    end

    it 'handles authorization errors' do
      instagram_channel.update(access_token: 'invalid_token')

      # Stub the request to return authorization error status
      stub_request(:get, %r{https://graph\.instagram\.com/.*?/Sender-id-.*?\?.*})
        .to_return(
          status: 401,
          body: { error: { message: 'unauthorized access token', code: 190 } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      messaging = dm_params[:entry][0]['messaging'][0]

      # The method should complete without raising an error
      expect do
        described_class.new(messaging, instagram_inbox).perform
      end.not_to raise_error
    end
  end

  context 'when lock to single conversation is disabled' do
    before do
      instagram_inbox.update!(lock_to_single_conversation: false)
    end

    it 'creates a new conversation if existing conversation is not present' do
      initial_count = Conversation.count
      messaging = dm_params[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.conversations.count).to eq(1)
      expect(Conversation.count).to eq(initial_count + 1)
    end

    it 'will not create a new conversation if last conversation is not resolved' do
      messaging = dm_params[:entry][0]['messaging'][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      existing_conversation = create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id,
                                                    contact_id: contact.id, status: :open)

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.conversations.last.id).to eq(existing_conversation.id)
    end

    it 'creates a new conversation if last conversation is resolved' do
      messaging = dm_params[:entry][0]['messaging'][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      existing_conversation = create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id,
                                                    contact_id: contact.id, status: :resolved)

      initial_count = Conversation.count

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.conversations.last.id).not_to eq(existing_conversation.id)
      expect(Conversation.count).to eq(initial_count + 1)
    end
  end

  context 'when lock to single conversation is enabled' do
    before do
      instagram_inbox.update!(lock_to_single_conversation: true)
    end

    it 'creates a new conversation if existing conversation is not present' do
      initial_count = Conversation.count
      messaging = dm_params[:entry][0]['messaging'][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.conversations.count).to eq(1)
      expect(Conversation.count).to eq(initial_count + 1)
    end

    it 'reopens last conversation if last conversation is resolved' do
      messaging = dm_params[:entry][0]['messaging'][0]
      contact = create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      existing_conversation = create(:conversation, account_id: account.id, inbox_id: instagram_inbox.id,
                                                    contact_id: contact.id, status: :resolved)

      initial_count = Conversation.count
      messaging = dm_params[:entry][0]['messaging'][0]

      described_class.new(messaging, instagram_inbox).perform

      expect(instagram_inbox.conversations.last.id).to eq(existing_conversation.id)
      expect(Conversation.count).to eq(initial_count)
    end
  end

  describe '#fetch_story_link' do
    let(:story_data) do
      {
        'story' => {
          'mention' => {
            'link' => 'https://example.com/story-link',
            'id' => '18094414321535710'
          }
        },
        'from' => {
          'username' => 'instagram_user',
          'id' => '2450757355263608'
        },
        'id' => 'story-source-id-123'
      }.with_indifferent_access
    end

    before do
      # Stub the HTTP request to Instagram API
      stub_request(:get, %r{https://graph\.instagram\.com/.*?fields=story,from})
        .to_return(
          status: 200,
          body: story_data.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )
    end

    it 'saves story information when story mention is processed' do
      messaging = story_mention_params[:entry][0][:messaging][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      described_class.new(messaging, instagram_inbox).perform

      message = instagram_inbox.messages.first

      expect(message.content).to include('instagram_user')
      expect(message.attachments.count).to eq(1)
      expect(message.content_attributes[:story_sender]).to eq('instagram_user')
      expect(message.content_attributes[:story_id]).to eq('18094414321535710')
      expect(message.content_attributes[:image_type]).to eq('story_mention')
    end

    it 'handles deleted stories' do
      # Override the stub for this test to return a 404 error
      stub_request(:get, %r{https://graph\.instagram\.com/.*?fields=story,from})
        .to_return(
          status: 404,
          body: { error: { message: 'Story not found', code: 1_609_005 } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      messaging = story_mention_params[:entry][0][:messaging][0]
      create_instagram_contact_for_sender(messaging['sender']['id'], instagram_inbox)
      described_class.new(messaging, instagram_inbox).perform

      message = instagram_inbox.messages.first

      expect(message.content).to eq('This story is no longer available.')
      expect(message.attachments.count).to eq(0)
    end
  end
end
