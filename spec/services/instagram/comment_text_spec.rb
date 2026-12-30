require 'rails_helper'

describe Instagram::CommentText do
  let!(:account) { create(:account) }
  let!(:channel) { create(:channel_instagram, account: account, instagram_id: 'connected-ig-account-id') }
  let(:inbox) { channel.inbox }

  def comment_value(overrides = {})
    {
      'from' => { 'id' => '999888777', 'username' => 'cliente_teste' },
      'media' => { 'id' => 'media-1', 'media_product_type' => 'FEED' },
      'id' => 'comment-1',
      'text' => 'Que produto lindo!'
    }.merge(overrides).with_indifferent_access
  end

  describe '#perform' do
    context 'with a new comment' do
      before { described_class.new(comment_value, channel).perform }

      it 'creates the commenter contact' do
        expect(inbox.contacts.count).to eq 1
        expect(inbox.contacts.last.additional_attributes['social_instagram_user_name']).to eq 'cliente_teste'
      end

      it 'creates a single comment conversation grouped by media' do
        conversation = inbox.conversations.last
        expect(inbox.conversations.count).to eq 1
        expect(conversation.additional_attributes['type']).to eq 'instagram_comment'
        expect(conversation.additional_attributes['instagram_media_id']).to eq 'media-1'
      end

      it 'creates an incoming comment message' do
        message = inbox.messages.last
        expect(message.message_type).to eq 'incoming'
        expect(message.content).to eq 'Que produto lindo!'
        expect(message.source_id).to eq 'comment-1'
        expect(message.content_attributes['type']).to eq 'instagram_comment'
        expect(message.content_attributes['instagram_comment_id']).to eq 'comment-1'
      end
    end

    it 'keeps the contact\'s other social profiles' do
      described_class.new(comment_value, channel).perform
      contact = inbox.contacts.last
      contact.update!(additional_attributes: contact.additional_attributes.merge('social_profiles' => { 'instagram' => 'cliente_teste',
                                                                                                        'facebook' => 'cliente.fb' }))

      described_class.new(comment_value('id' => 'comment-2'), channel).perform

      expect(contact.reload.additional_attributes['social_profiles']).to eq('instagram' => 'cliente_teste', 'facebook' => 'cliente.fb')
    end

    it 'ignores comments authored by the connected account itself' do
      described_class.new(comment_value('from' => { 'id' => channel.instagram_id, 'username' => 'self' }), channel).perform

      expect(inbox.conversations.count).to eq 0
      expect(inbox.messages.count).to eq 0
    end

    it 'is idempotent for the same comment id' do
      2.times { described_class.new(comment_value, channel).perform }

      expect(inbox.messages.count).to eq 1
    end

    it 'groups multiple comments on the same media into one conversation' do
      described_class.new(comment_value('id' => 'c1', 'text' => 'primeiro'), channel).perform
      described_class.new(comment_value('id' => 'c2', 'text' => 'segundo'), channel).perform

      expect(inbox.conversations.count).to eq 1
      expect(inbox.messages.count).to eq 2
    end
  end

  describe 'comments without a commenter id' do
    let(:comment_without_id) { comment_value('from' => { 'username' => 'cliente_teste' }) }
    let(:lookup_url) { "#{channel.base_uri}/comment-1" }

    it 'reads the author from the comment before creating the contact' do
      stub_request(:get, lookup_url)
        .with(query: hash_including('fields' => 'from'))
        .to_return(status: 200, body: { from: { id: '999888777', username: 'cliente_teste' }, id: 'comment-1' }.to_json,
                   headers: { 'Content-Type' => 'application/json' })

      described_class.new(comment_without_id, channel).perform

      expect(inbox.contact_inboxes.pluck(:source_id)).to eq(['999888777'])
      expect(inbox.messages.last.source_id).to eq('comment-1')
    end

    it 'reports the event instead of keying a contact on the username when the author cannot be resolved' do
      stub_request(:get, lookup_url).with(query: hash_including('fields' => 'from'))
                                    .to_return(status: 400, body: { error: { message: 'bad' } }.to_json,
                                               headers: { 'Content-Type' => 'application/json' })
      tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
      allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

      expect { described_class.new(comment_without_id, channel).perform }.not_to change(Message, :count)

      expect(inbox.contact_inboxes).to be_empty
      expect(ChatwootExceptionTracker).to have_received(:new).with(kind_of(described_class::AuthorMissingError), account: account)
    end
  end

  it 'ignores comment notifications while Instagram comments are disabled' do
    GlobalConfig.clear_cache
    entry = [{ 'id' => channel.instagram_id, 'time' => 1, 'changes' => [{ 'field' => 'comments', 'value' => comment_value }] }]
    expect(described_class).not_to receive(:new)

    Webhooks::InstagramEventsJob.perform_now(entry)

    expect(inbox.messages.count).to eq 0
  end

  describe 'routing via Webhooks::InstagramEventsJob' do
    around { |example| with_instagram_comments_enabled { example.run } }

    let(:comment_entry) do
      [{ 'id' => channel.instagram_id, 'time' => 1,
         'changes' => [{ 'field' => 'comments', 'value' => comment_value }] }]
    end

    it 'routes comment change events to Instagram::CommentText' do
      expect(described_class).to receive(:new).with(kind_of(Hash), kind_of(Channel::Instagram)).and_call_original
      Webhooks::InstagramEventsJob.perform_now(comment_entry)
    end

    it 'does not treat a real comment change as a test event' do
      expect(Instagram::TestEventService).not_to receive(:new)
      Webhooks::InstagramEventsJob.perform_now(comment_entry)
    end

    it 'does not log the comment text or the commenter username' do
      logged = []
      allow(Rails.logger).to receive(:info) { |message| logged << message.to_s }

      Webhooks::InstagramEventsJob.perform_now(comment_entry)

      expect(logged.join).not_to include('Que produto lindo', 'cliente_teste')
    end

    %w[live_comments mentions].each do |field|
      it "ignores unsupported #{field} changes instead of treating them as Meta test events (#15494)" do
        entry = [{ 'id' => channel.instagram_id, 'time' => 1, 'changes' => [{ 'field' => field, 'value' => comment_value }] }]
        expect(Instagram::TestEventService).not_to receive(:new)
        expect(described_class).not_to receive(:new)

        expect { Webhooks::InstagramEventsJob.perform_now(entry) }.not_to raise_error
      end
    end

    it 'also handles entry-level comment payloads (field/value on the entry)' do
      entry_level = [{ 'id' => channel.instagram_id, 'time' => 1, 'field' => 'comments', 'value' => comment_value }]
      expect(described_class).to receive(:new).with(kind_of(Hash), kind_of(Channel::Instagram)).and_call_original
      Webhooks::InstagramEventsJob.perform_now(entry_level)
    end
  end
end
