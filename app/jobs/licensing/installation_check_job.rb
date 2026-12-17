# Hourly: re-verifies the installed license from scratch, records state changes in the audit
# log, and (when configured) sends the optional heartbeat.
class Licensing::InstallationCheckJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    return unless Licensing::Installation.enabled?

    previous = Licensing::Installation.status.state
    current = Licensing::Installation.refresh_status!
    log_transition(previous, current)
    Licensing::Installation::Heartbeat.new.perform if Licensing::Installation::Heartbeat.configured?
  end

  private

  def log_transition(previous, current)
    return if previous == current.state

    InstallationLicenseEvent.record!('state_changed', license_id: current.license_id,
                                                      data: { from: previous, to: current.state, reason: current.reason })
    Rails.logger.warn("[licensing:installation] state #{previous} -> #{current.state} #{current.reason}")
  end
end
