module Enterprise::Concerns::AccountUser
  extend ActiveSupport::Concern

  included do
    belongs_to :custom_role, optional: true
    belongs_to :agent_capacity_policy, optional: true

    validate :custom_role_belongs_to_account, if: -> { will_save_change_to_custom_role_id? || will_save_change_to_account_id? }
    after_commit :start_cloud_trial, on: [:create, :update], if: -> { administrator? && saved_change_to_role? }
  end

  private

  def custom_role_belongs_to_account
    return if custom_role_id.blank?
    return if custom_role&.account_id == account_id

    errors.add(:custom_role, 'must belong to the same account')
  end

  # A Stripe-billed cloud account starts its trial when it gets its first administrator, the person it bills: for Super
  # Admin and Platform API accounts, when an admin is added or an agent is promoted. Signups pick their billing currency
  # in onboarding, which starts the trial instead. An account that already has an admin keeps its billing.
  def start_cloud_trial
    return if account.custom_attributes['onboarding_step'].present?
    return if earlier_administrators.exists?

    Enterprise::Billing::TrialService.new(account: account).start
  end

  # Admins added together each see the other, so the one that became an admin first starts the trial (ties go to the
  # lower id). TrialService#start claims it under a lock, so an admin whose earlier peer hasn't committed yet is harmless.
  def earlier_administrators
    table = self.class.arel_table
    earlier = table[:updated_at].lt(updated_at).or(table[:updated_at].eq(updated_at).and(table[:id].lt(id)))
    account.account_users.administrator.where.not(id: id).where(earlier)
  end
end
