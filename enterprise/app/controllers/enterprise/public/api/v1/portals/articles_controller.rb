module Enterprise::Public::Api::V1::Portals::ArticlesController
  private

  def search_articles
    if @portal.account.feature_enabled?('help_center_embedding_search')
      @articles = @articles.vector_search(list_params.merge(account_id: @portal.account_id)) if list_params[:query].present?
    else
      super
    end
  end

  # Help centers on the shared Cloud domain keep links to Chatwoot followed and mark other links as user-generated.
  def render_article_content(content)
    return super unless ChatwootApp.chatwoot_cloud? && @portal.custom_domain.blank?

    chatwoot_urls = [ENV.fetch('FRONTEND_URL'), @portal.help_center_url, @global_config['BRAND_URL']]
    ChatwootMarkdownRenderer.new(content).render_article(followed_hosts: chatwoot_urls.map { |url| URI.parse(url).host })
  end
end
