module PortalPasswordProtection
  extend ActiveSupport::Concern

  ACCESS_DURATION = 7.days

  included do
    has_secure_password validations: false
    # Signs visitors in to a password protected portal; changing the password invalidates issued tokens.
    generates_token_for(:access, expires_in: ACCESS_DURATION) { password_salt }

    validates :password, presence: true, if: -> { password_protected? && password_digest.blank? }
    validate :ensure_not_linked_to_inboxes, if: :password_protected?
    before_save -> { self.password_digest = nil }, unless: :password_protected?
  end

  def visibility
    config_value('visibility').presence || 'public'
  end

  def password_protected?
    visibility == 'private_with_password'
  end

  private

  def ensure_not_linked_to_inboxes
    errors.add(:base, I18n.t('portals.password_protected.linked_to_inboxes')) if inboxes.exists?
  end
end
