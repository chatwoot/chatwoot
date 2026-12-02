class Whatsapp::CallCaptureJob < ApplicationJob
  queue_as :low

  # Meta keeps the media for 7 days, so a few spaced retries cover a slow network or a delayed upload.
  # Once they run out the call simply has no recording or transcript, so stop instead of retrying for days.
  retry_on Down::Error, Whatsapp::CallCaptureService::MediaUnavailable, wait: 30.seconds, attempts: 5 do |job, error|
    Rails.logger.warn("[WHATSAPP CALL] gave up on #{job.arguments[1]} for call #{job.arguments[0]}: #{error.class} #{error.message}")
  end
  discard_on Whatsapp::CallCaptureService::MediaRejected do |job, error|
    Rails.logger.warn("[WHATSAPP CALL] #{job.arguments[1]} for call #{job.arguments[0]} rejected: #{error.message}")
  end

  def perform(call_id, event, media_id)
    call = Call.find_by(id: call_id)
    return if call.blank?

    Whatsapp::CallCaptureService.new(call: call, event: event, media_id: media_id).perform
  end
end
