module InboxPortalPasswordProtection
  extend ActiveSupport::Concern

  included do
    validate :ensure_portal_is_public, if: :will_save_change_to_portal_id?
  end

  private

  # The widget cannot sign visitors in to a password protected help center.
  def ensure_portal_is_public
    errors.add(:portal, I18n.t('errors.inboxes.portal.password_protected')) if portal&.password_protected?
  end
end
