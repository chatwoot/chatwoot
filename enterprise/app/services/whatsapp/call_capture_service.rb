# Stores what Meta captured on a WhatsApp call. The recording audio and the transcript each arrive in their
# own webhook after the call ends, carrying a media id that stays downloadable for 7 days.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording
class Whatsapp::CallCaptureService
  RECORDING_EVENT = 'call_recording_available'.freeze
  # Meta's docs name it call_transcription_available, but live webhooks send call_transcript_available
  TRANSCRIPT_EVENTS = %w[call_transcript_available call_transcription_available].freeze
  EVENTS = [RECORDING_EVENT, *TRANSCRIPT_EVENTS].freeze

  # Worth retrying: Meta hasn't made the media available yet, or rate-limited or failed the lookup
  class MediaUnavailable < StandardError; end
  # Not worth retrying: the media is gone, or the channel's token can't read it
  class MediaRejected < StandardError; end

  RETRYABLE_LOOKUP_CODES = [404, 429].freeze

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

  def attach_recording
    file = download
    call.with_lock do
      next if call.recording.attached?

      call.recording.attach(io: file, filename: "call-recording-#{call.id}.ogg", content_type: file.content_type.presence || 'audio/ogg')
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
    check_lookup!(response)

    url = response.parsed_response.is_a?(Hash) ? response.parsed_response['url'] : nil
    raise MediaUnavailable, "media #{media_id} lookup returned no url" if url.blank?

    Down.download(url, headers: channel.api_headers)
  end

  def check_lookup!(response)
    return if response.success?

    message = "media #{media_id} lookup failed: #{response.code}"
    raise MediaUnavailable, message if RETRYABLE_LOOKUP_CODES.include?(response.code) || response.code >= 500

    channel.authorization_error! if response.unauthorized?
    raise MediaRejected, message
  end

  def channel
    @channel ||= call.inbox.channel
  end
end
