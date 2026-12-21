# == Schema Information
#
# Table name: zbs_template_designs
#
#  id               :bigint           not null, primary key
#  layout           :jsonb            not null
#  name             :string           not null
#  note             :text
#  params           :jsonb            not null
#  preview_url      :string
#  rejection_reason :text
#  status           :integer          default("draft"), not null
#  submitted_at     :datetime
#  tag              :integer          default(1), not null
#  template_type    :integer          default(1), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  created_by_id    :bigint
#  inbox_id         :bigint           not null
#  zalo_template_id :string
#
# Indexes
#
#  index_zbs_template_designs_on_account_id                     (account_id)
#  index_zbs_template_designs_on_inbox_id                       (inbox_id)
#  index_zbs_template_designs_on_inbox_id_and_zalo_template_id  (inbox_id,zalo_template_id) UNIQUE WHERE (zalo_template_id IS NOT NULL)
#
# Foreign Keys
#
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# A ZBS template designed in miConnect. It is submitted to Zalo for review; once Zalo enables it, the
# inbox's template sync picks it up like any other approved template of the OA.
class ZbsTemplateDesign < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  belongs_to :created_by, class_name: 'User', optional: true

  enum :status, { draft: 0, pending_review: 1, enabled: 2, rejected: 3, disabled: 4 }

  validates :name, presence: true
  validate :inbox_must_be_zalo_oa

  private

  def inbox_must_be_zalo_oa
    errors.add(:inbox, 'must be a Zalo OA inbox') unless inbox&.channel_type == 'Channel::ZaloOa'
  end
end
