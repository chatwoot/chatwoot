module PortalAnalyticsHelper
  def portal_google_tags_allowed?
    true
  end
end

PortalAnalyticsHelper.prepend_mod_with('PortalAnalyticsHelper')
