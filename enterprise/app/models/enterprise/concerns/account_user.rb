module Enterprise::Concerns::AccountUser
  extend ActiveSupport::Concern

  included do
    belongs_to :custom_role, optional: true
    belongs_to :agent_capacity_policy, optional: true

    validate :custom_role_belongs_to_account, if: -> { will_save_change_to_custom_role_id? || will_save_change_to_account_id? }
  end

  private

  def custom_role_belongs_to_account
    return if custom_role_id.blank?
    return if custom_role&.account_id == account_id

    errors.add(:custom_role, 'must belong to the same account')
  end
end
