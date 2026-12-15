class Api::V1::Accounts::Articles::VersionsController < Api::V1::Accounts::BaseController
  before_action :ensure_version_history_enabled!
  before_action :fetch_article
  before_action :fetch_version, only: [:show, :restore]

  def index
    @versions = @article.versions.includes(:user)
  end

  def show; end

  def restore
    @article.restore_version!(@version)
  end

  private

  def ensure_version_history_enabled!
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?('article_version_history')
  end

  def fetch_article
    portal = Current.account.portals.find_by!(slug: params[:portal_id])
    @article = portal.articles.find(params[:article_id])
    authorize @article, action_name == 'restore' ? :update? : :show?
  end

  def fetch_version
    @version = @article.versions.find(params[:id])
  end
end
