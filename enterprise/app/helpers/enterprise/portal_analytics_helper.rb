module Enterprise::PortalAnalyticsHelper
  def portal_google_tags_allowed?
    return super unless ChatwootApp.chatwoot_cloud?

    host = request.host.downcase.delete_suffix('.')
    %w[chatwoot.com chatwoot.help].none? { |domain| host == domain || host.end_with?(".#{domain}") }
  end
end
