# Status of the on-prem installation license and the upload form for a renewed license file.
class SuperAdmin::InstallationLicensesController < SuperAdmin::ApplicationController
  def show
    @enabled = Licensing::Installation.enabled?
    return unless @enabled

    @status = Licensing::Installation.refresh_status!
    @usage = Licensing::Installation.usage
    @fingerprint = Licensing::Installation::Fingerprint.current
    @events = InstallationLicenseEvent.order(id: :desc).limit(10)
  end

  def create
    token = params[:license_file].respond_to?(:read) ? params[:license_file].read : params[:license_text]
    status = Licensing::Installation.install!(token.to_s, source: "super_admin:#{current_super_admin&.id}")
    redirect_to super_admin_installation_license_path, notice: t('super_admin.installation_license.installed', state: status.state)
  rescue Licensing::Installation::Token::Invalid => e
    redirect_to super_admin_installation_license_path, alert: t('super_admin.installation_license.rejected', reason: e.message)
  end
end
