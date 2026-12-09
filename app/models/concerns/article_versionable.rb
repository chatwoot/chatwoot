# Keeps a copy of an article's live title and content each time it is published,
# so an older version can be loaded back into the draft and republished.
module ArticleVersionable
  extend ActiveSupport::Concern

  MAX_VERSIONS = 20

  included do
    has_many :versions,
             -> { order(created_at: :desc, id: :desc) },
             class_name: 'ArticleVersion',
             dependent: :delete_all,
             inverse_of: :article

    after_save :record_published_version, if: :record_version?
  end

  # Loads the version into the draft fields; the live article changes only when the draft is published.
  # Skips the updated_at bump, like draft autosaves, since the public article is untouched.
  def restore_version!(version)
    assign_attributes(draft_title: version.title, draft_content: version.content)
    save!(touch: false)
  end

  private

  def record_version?
    account.feature_enabled?('article_version_history') && published_text_changed?
  end

  def published_text_changed?
    published? && (saved_change_to_status? || saved_change_to_title? || saved_change_to_content?)
  end

  def record_published_version
    record_previous_live_version if versions.none?
    return if matches_latest_version?

    versions.create!(account_id: account_id, user: Current.user, title: title, content: content)
    prune_old_versions
  end

  # Articles published before version history existed have no copy of their
  # live text yet; save it before it is replaced.
  def record_previous_live_version
    return unless status_before_last_save == 'published'
    return unless saved_change_to_title? || saved_change_to_content?

    versions.create!(
      account_id: account_id,
      title: title_before_last_save,
      content: content_before_last_save,
      created_at: updated_at_before_last_save
    )
  end

  def matches_latest_version?
    latest_version = versions.first
    latest_version.present? && latest_version.title == title && latest_version.content == content
  end

  def prune_old_versions
    stale_version_ids = versions.offset(MAX_VERSIONS).pluck(:id)
    ArticleVersion.where(id: stale_version_ids).delete_all if stale_version_ids.any?
  end
end
