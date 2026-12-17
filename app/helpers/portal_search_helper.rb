module PortalSearchHelper
  def search_results_heading(query)
    return I18n.t('public_portal.search.results') if query.blank?

    I18n.t('public_portal.search.results_for', query: query)
  end
end
