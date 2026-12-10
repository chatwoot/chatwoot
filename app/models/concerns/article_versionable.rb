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

  def restore_version!(version)
    return restore_unpublished_version!(version) unless published?

    if version.title == title && version.content == content
      assign_attributes(draft_title: nil, draft_content: nil)
    else
      assign_attributes(draft_title: version.title, draft_content: version.content)
    end
    save!(touch: false)
  end

  private

  def restore_unpublished_version!(version)
    update!(title: version.title, content: version.content, draft_title: nil, draft_content: nil)
  end

  def record_version?
    account.feature_enabled?('article_version_history') && (published_text_changed? || left_published?)
  end

  def left_published?
    saved_change_to_status? && status_before_last_save == 'published'
  end

  def published_text_changed?
    published? && (saved_change_to_status? || saved_change_to_title? || saved_change_to_content?)
  end

  def record_published_version
    record_previous_live_version if versions.none?
    return unless published?
    return if matches_latest_version?

    versions.create!(account_id: account_id, user: Current.user, title: title, content: content)
    prune_old_versions
  end

  def record_previous_live_version
    return unless status_before_last_save == 'published'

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
