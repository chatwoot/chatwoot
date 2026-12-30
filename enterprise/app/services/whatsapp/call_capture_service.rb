# Stores what Meta captured on a WhatsApp call. The recording audio and the transcript each arrive in their
# own webhook after the call ends, carrying a media id that stays downloadable for 7 days.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording
class Whatsapp::CallCaptureService
  RECORDING_EVENT = 'call_recording_available'.freeze
  # Meta's docs name it call_transcription_available, but live webhooks send call_transcript_available
  TRANSCRIPT_EVENTS = %w[call_transcript_available call_transcription_available].freeze
  EVENTS = [RECORDING_EVENT, *TRANSCRIPT_EVENTS].freeze

  class MediaUnavailable < StandardError; end

  pattr_initialize [:call!, :event!, :media_id!]

  def perform
    event == RECORDING_EVENT ? store_recording : store_transcript
  end

  private

  # Like the transcript, a retry after a failed rebroadcast skips the download but still rebroadcasts
  def store_recording
    attach_recording unless call.recording.attached?
    # Rebroadcast the call bubble so connected clients pick up its recording_url
    call.message&.send_update_event if call.recording.attached?
  end

  # Upload before attaching: attach(io:) saves the attachment first and uploads after commit, so a failed upload
  # would leave a recording that looks attached with no audio behind it, and every retry would skip it
  def attach_recording
    file = download
    blob = ActiveStorage::Blob.create_and_upload!(
      io: file, filename: "call-recording-#{call.id}.ogg", content_type: file.content_type.presence || 'audio/ogg'
    )
    call.with_lock do
      if call.recording.attached?
        # A duplicate webhook stored the recording first
        blob.purge_later
      else
        call.recording.attach(blob)
      end
    end
  end

  # Split like Voice::CallTranscriptionService, so a retry after a publish failure still publishes the stored transcript
  def store_transcript
    save_transcript if call.transcript.blank?
    # The transcript is already stored, so this only reindexes and rebroadcasts the call bubble, as for Twilio
    Voice::CallTranscriptionService.new(call: call).perform if call.transcript.present?
  end

  def save_transcript
    # Meta's flat rendering of the call, each turn prefixed with [Business] or [Customer]
    text = JSON.parse(download.read).dig('transcript', 'text')
    call.update!(transcript: text) if text.present?
  end

  # The webhook's own URL lasts 5 minutes; the media id gives a fresh one, so a retried job still downloads
  def download
    response = HTTParty.get(channel.media_url(media_id), headers: channel.api_headers)
    url = response.parsed_response['url'] if response.success? && response.parsed_response.is_a?(Hash)
    raise MediaUnavailable, "media #{media_id} lookup failed: #{response.code}" if url.blank?

    Down.download(url, headers: channel.api_headers)
  end

  def channel
    @channel ||= call.inbox.channel
  end
end
