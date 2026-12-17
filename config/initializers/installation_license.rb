# Total shutdown of an on-prem installation whose license is missing, invalid or past its grace period.
#
# Defined here (not in app/ or lib/) because middleware is instantiated while the app boots, before
# autoloaded constants are safe to resolve. All licensing logic is looked up lazily per request.
class InstallationLicenseMiddleware
  # Operators must still be able to sign in to Super Admin and install a renewed license.
  ALLOWED_PREFIXES = %w[/health /super_admin /assets /packs /vite /vite-dev /vite-test /brand-assets /installation /favicon].freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    path = env['PATH_INFO'].to_s
    return @app.call(env) if allowed?(path)

    status = Licensing::Installation.enabled? ? Licensing::Installation.status : nil
    return @app.call(env) if status.nil? || status.operational?

    blocked_response(env, status)
  rescue StandardError => e
    # Licensing must never be a reason for a 500 on its own; fall through on internal errors.
    Rails.logger.error("[licensing:installation] middleware error #{e.class}: #{e.message}")
    @app.call(env)
  end

  private

  def allowed?(path)
    ALLOWED_PREFIXES.any? { |prefix| path == prefix || path.start_with?("#{prefix}/") || (prefix == '/favicon' && path.start_with?(prefix)) }
  end

  def blocked_response(env, status)
    headers = { 'X-License-State' => status.state, 'Cache-Control' => 'no-store' }
    json = env['PATH_INFO'].to_s.start_with?('/api', '/webhooks') || env['HTTP_ACCEPT'].to_s.include?('json')
    if json
      body = { code: 'installation_license_invalid', message: 'This installation is not licensed.', state: status.state }.to_json
      [402, headers.merge('Content-Type' => 'application/json'), [body]]
    else
      html = '<!doctype html><meta charset="utf-8"><title>License required</title>' \
             '<body style="font-family:sans-serif;max-width:40rem;margin:4rem auto"><h1>License required</h1>' \
             "<p>This installation is not licensed (#{ERB::Util.h(status.state)}). Please contact your vendor.</p>" \
             "<p>Installation ID: <code>#{ERB::Util.h(status.installation_id)}</code></p>#{first_run_setup_link}</body>"
      [402, headers.merge('Content-Type' => 'text/html; charset=utf-8'), [html]]
    end
  end

  # / is deliberately blocked, same as everything else, once there is data to protect — but on a
  # brand-new install (the vendor's db:seed sets this Redis flag) there is none yet, and the
  # operator has no way to discover /installation/onboarding (DashboardController's own redirect
  # from "/" to it never runs, since this middleware sits in front of all routing). Surface it
  # here instead of adding "/" to ALLOWED_PREFIXES, so an installation with real tenants stays
  # fully blocked once its license lapses.
  def first_run_setup_link
    return '' unless ::Redis::Alfred.get(::Redis::Alfred::TEKOMI_INSTALLATION_ONBOARDING)

    '<p><a href="/installation/onboarding">Setting this installation up for the first time? Create the admin account →</a></p>'
  rescue StandardError
    ''
  end
end

Rails.application.config.middleware.insert_before(0, InstallationLicenseMiddleware)
