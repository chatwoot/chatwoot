module PortalAnalyticsHelper
  # Google tags can run arbitrary tracking on the page's origin. Never render
  # customer-configured tags on installation domains or Chatwoot-owned domains.
  def portal_google_tags_allowed?(portal)
    host = normalize_google_tag_hostname(request.host)
    custom_domain = normalize_google_tag_hostname(portal.custom_domain)
    return false if custom_domain.blank? || host != custom_domain
    return false if google_tag_installation_hostnames.include?(host)

    %w[chatwoot.com chatwoot.help chatwoot.dev].none? { |domain| host == domain || host.end_with?(".#{domain}") }
  end

  private

  def google_tag_installation_hostnames
    %w[FRONTEND_URL HELPCENTER_URL].map { |key| normalize_google_tag_hostname(URI.parse(ENV.fetch(key, '')).host) }
  end

  def normalize_google_tag_hostname(host)
    host.to_s.downcase.delete_suffix('.')
  end
end
