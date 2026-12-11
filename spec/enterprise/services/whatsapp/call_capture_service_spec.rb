require 'rails_helper'

describe Whatsapp::CallCaptureService do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account,
                              validate_provider_config: false, sync_templates: false)
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message) do
    create(:message, conversation: conversation, account: account, inbox: inbox, content_type: 'voice_call', message_type: 'incoming')
  end
  let(:call) do
    create(:call, account: account, inbox: inbox, conversation: conversation, contact: conversation.contact, message: message,
                  provider: :whatsapp, direction: :incoming, status: 'completed', provider_call_id: 'wacid_abc')
  end
  let(:media_download_url) { 'https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=1' }

  before do
    stub_request(:get, /message_templates/)
    stub_request(:get, %r{graph\.facebook\.com/v13\.0/media_1}).to_return(
      status: 200, body: { url: media_download_url }.to_json, headers: { 'Content-Type' => 'application/json' }
    )
  end

  def capture(event)
    described_class.new(call: call, event: event, media_id: 'media_1').perform
  end

  describe 'a recording' do
    before do
      stub_request(:get, media_download_url).to_return(
        status: 200, body: Rails.root.join('spec/assets/sample.ogg').read, headers: { 'Content-Type' => 'audio/ogg' }
      )
    end

    it 'stores the audio on the call and rebroadcasts the call bubble' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      capture('call_recording_available')

      expect(call.reload.recording).to be_attached
      expect(call.recording.content_type).to eq('audio/ogg')
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Message::MESSAGE_UPDATED, anything, hash_including(message: message))
    end

    it 'keeps the first recording when Meta delivers it again, but still rebroadcasts it in case an earlier one failed' do
      call.recording.attach(io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'first.ogg', content_type: 'audio/ogg')
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      capture('call_recording_available')

      expect(call.reload.recording.filename.to_s).to eq('first.ogg')
      expect(a_request(:get, media_download_url)).not_to have_been_made
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Message::MESSAGE_UPDATED, anything, hash_including(message: message))
    end

    it 'leaves the call without a recording when the storage upload fails, so the retry stores it' do
      allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(StandardError, 'storage down')

      expect { capture('call_recording_available') }.to raise_error(StandardError, 'storage down')
      expect(call.reload.recording).not_to be_attached

      allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original
      capture('call_recording_available')

      expect(call.reload.recording).to be_attached
      expect(call.recording.download).to eq(Rails.root.join('spec/assets/sample.ogg').binread)
    end

    it 'fails so the job retries when Meta cannot find the media yet' do
      stub_request(:get, %r{graph\.facebook\.com/v13\.0/media_1}).to_return(status: 404, body: '{}')

      expect { capture('call_recording_available') }.to raise_error(described_class::MediaUnavailable)
    end

    it 'retries when the lookup answers without a download url' do
      stub_request(:get, %r{graph\.facebook\.com/v13\.0/media_1}).to_return(status: 200, body: '<html></html>')

      expect { capture('call_recording_available') }.to raise_error(described_class::MediaUnavailable)
    end
  end

  describe 'a transcript' do
    let(:transcript_document) do
      {
        metadata: { audio: { duration: 21.76 } },
        transcript: {
          text: '[Business] Hello, how about you? [Customer] Hey, I am good.',
          language: 'en',
          segments: [{ id: 1, speaker: 'Business', channel: 0, text: 'Hello, how about you?' }]
        }
      }.to_json
    end

    before do
      stub_request(:get, media_download_url).to_return(
        status: 200, body: transcript_document, headers: { 'Content-Type' => 'application/json' }
      )
    end

    it 'stores the speaker-labelled transcript on the call and rebroadcasts the call bubble' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      capture('call_transcript_available')

      expect(call.reload.transcript).to eq('[Business] Hello, how about you? [Customer] Hey, I am good.')
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Message::MESSAGE_UPDATED, anything, hash_including(message: message))
    end

    it 'does not run our own transcription for the call' do
      expect(Llm::SpeechToTextService).not_to receive(:new)

      capture('call_transcript_available')
    end

    it 'keeps a transcript the call already has, but still publishes it in case an earlier publish failed' do
      call.update!(transcript: 'earlier')
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      capture('call_transcript_available')

      expect(call.reload.transcript).to eq('earlier')
      expect(a_request(:get, media_download_url)).not_to have_been_made
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Message::MESSAGE_UPDATED, anything, hash_including(message: message))
    end

    it 'publishes nothing when Meta sends an empty transcript' do
      stub_request(:get, media_download_url).to_return(
        status: 200, body: { transcript: { text: '', segments: [] } }.to_json, headers: { 'Content-Type' => 'application/json' }
      )
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      capture('call_transcript_available')

      expect(call.reload.transcript).to be_nil
      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Message::MESSAGE_UPDATED, anything, anything)
    end
  end
end
