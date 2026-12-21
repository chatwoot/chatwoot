# == Schema Information
#
# Table name: data_exports
#
#  id                   :bigint           not null, primary key
#  artifacts_expired_at :datetime
#  completed_at         :datetime
#  data_type            :string           default("contacts"), not null
#  error_message        :text
#  export_options       :jsonb            not null
#  name                 :string           not null
#  notification_sent_at :datetime
#  processed_records    :integer          default(0), not null
#  started_at           :datetime
#  status               :integer          default("pending"), not null
#  total_records        :integer
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  active_run_id        :string
#  initiated_by_id      :bigint
#
# Indexes
#
#  index_active_data_exports_on_account_and_id  (account_id,id) WHERE (status = ANY (ARRAY[0, 1]))
#  index_data_exports_on_account_id_and_id      (account_id,id)
#  index_data_exports_on_initiated_by_id        (initiated_by_id)
#  index_data_exports_on_unexpired_completion   (completed_at) WHERE (artifacts_expired_at IS NULL)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (initiated_by_id => users.id) ON DELETE => nullify
#
class DataExport < ApplicationRecord
  FILE_RETENTION = 30.days
  DOWNLOAD_URL_TTL = 5.minutes

  belongs_to :account
  belongs_to :initiated_by, class_name: 'User', optional: true
  has_one_attached :export_file
  attr_readonly :account_id, :initiated_by_id, :export_options

  enum :status, { pending: 0, processing: 1, completed: 2, failed: 3 }

  validates :name, presence: true
  validates :data_type, inclusion: { in: %w[contacts conversations] }
  validates :export_options, presence: true

  after_destroy_commit :remove_staging, if: -> { data_type == 'conversations' }

  scope :active, -> { where(status: [:pending, :processing]) }

  def retryable?
    !expired? && (failed? || stalled?)
  end

  def owns_run?(run_id)
    processing? && active_run_id == run_id
  end

  def stalled?
    (pending? || processing?) && updated_at <= DataImport::IMPORT_STALLED_AFTER.ago
  end

  def downloadable?
    completed? && !expired? && download_expires_in.positive? && export_file.attached? && DataExports::Storage.private?(export_file.blob.service)
  end

  def expires_at
    completed_at && (completed_at + FILE_RETENTION)
  end

  def expired?
    artifacts_expired_at.present? || (expires_at.present? && expires_at <= Time.current)
  end

  def download_expires_in
    return 0 unless expires_at

    (expires_at - Time.current).floor.clamp(0, DOWNLOAD_URL_TTL.to_i)
  end

  def requester_authorized?(membership = account.account_users.find_by(user_id: initiated_by_id))
    membership && DataExportPolicy.new({ user: initiated_by, account: account, account_user: membership }, self).show?
  end

  private

  def remove_staging
    DataExports::CleanupJob.perform_later(id)
  end
end
