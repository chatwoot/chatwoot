# The TwiML the voice webhooks answer with, for one inbox and the leg Twilio asks about: an
# agent's browser connection (`from` is `client:agent-…`) or the contact's phone
class Voice::Provider::Twilio::TwimlBuilder
  # The playlist Twilio plays to a waiting participant when a conference sets no waitUrl
  DEFAULT_WAIT_URL = 'https://s3.amazonaws.com/com.twilio.sounds.music/index.xml'.freeze
  # Bounded hold clip played between wait-deadline checks so an inbound caller is never stranded
  HOLD_MUSIC_PATH = 'audio/dashboard/hold-music.mp3'.freeze
  WAIT_PAUSE_SECONDS = 5

  pattr_initialize [:inbox!, { from: '' }]

  def reject
    Twilio::TwiML::VoiceResponse.new(&:reject).to_s
  end

  def hangup
    Twilio::TwiML::VoiceResponse.new(&:hangup).to_s
  end

  # Told to the caller in place of the conference, before the call ends
  def announcement(kind)
    Twilio::TwiML::VoiceResponse.new do |response|
      Voice::CallAnnouncement.new(inbox, kind).speak(response)
      response.hangup
    end.to_s
  end

  def conference(call)
    conference_sid = Voice::Provider::Twilio::ConferenceService.new(call: call).ensure_conference_sid

    Twilio::TwiML::VoiceResponse.new.tap do |response|
      response.dial do |dial|
        dial.conference(
          conference_sid,
          start_conference_on_enter: agent_leg?,
          end_conference_on_exit: false,
          record: call.recording_enabled? ? 'record-from-start' : 'do-not-record',
          recording_status_callback: url_helpers.twilio_voice_recording_status_url(phone: phone_digits),
          recording_status_callback_event: 'completed',
          recording_status_callback_method: 'POST',
          status_callback: url_helpers.twilio_voice_conference_status_url(phone: phone_digits),
          status_callback_event: 'start end join leave',
          status_callback_method: 'POST',
          participant_label: participant_label,
          **leg_audio_options(call)
        )
      end
    end.to_s
  end

  # What an inbound caller hears until an agent joins: the greeting once on the first turn,
  # then a bounded hold clip and a redirect back here so each turn re-checks the ring deadline.
  def wait(call_sid:, include_greeting: true)
    Twilio::TwiML::VoiceResponse.new do |response|
      greeting.speak(response) if include_greeting && greeting.enabled?
      response.play(url: hold_music_url)
      response.redirect(wait_loop_url(call_sid), method: 'GET')
    end.to_s
  end

  # Short silent pause inside waitUrl while Twilio moves the caller out of the conference
  # (or when the call has already ended). Redirects back with hold=1 so if the caller is
  # still waiting on the next turn, it re-checks without replaying the greeting.
  def wait_pause(call_sid:)
    Twilio::TwiML::VoiceResponse.new do |response|
      response.pause(length: WAIT_PAUSE_SECONDS)
      response.redirect(wait_loop_url(call_sid), method: 'GET')
    end.to_s
  end

  private

  def agent_leg?
    from.start_with?('client:')
  end

  def participant_label
    agent_leg? ? from.delete_prefix('client:') : 'contact'
  end

  # Every inbound caller waits through our wait document so each turn plays a bounded clip
  # and enforces the inbox's ring deadline even if Sidekiq stalls. Twilio's waitUrl requests
  # carry no CallSid, so the URL names the call. Agent and outbound legs keep Twilio's defaults.
  def leg_audio_options(call)
    return {} if agent_leg? || !call.incoming?

    { wait_url: url_helpers.twilio_voice_wait_url(phone: phone_digits, call_sid: call.provider_call_id), wait_method: 'GET' }
  end

  def wait_loop_url(call_sid)
    url_helpers.twilio_voice_wait_url({ phone: phone_digits, hold: 1, call_sid: call_sid }.compact_blank)
  end

  def hold_music_url
    URI.join(url_helpers.root_url, HOLD_MUSIC_PATH).to_s
  end

  def greeting
    @greeting ||= Voice::CallAnnouncement.new(inbox, :greeting)
  end

  def phone_digits
    inbox.channel.phone_number.delete_prefix('+')
  end

  def url_helpers
    Rails.application.routes.url_helpers
  end
end
