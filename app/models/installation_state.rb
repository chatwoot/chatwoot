# == Schema Information
#
# Table name: installation_states
#
#  id                    :bigint           not null, primary key
#  high_water_at         :datetime
#  last_heartbeat_at     :datetime
#  last_heartbeat_status :string
#  license_issued_at     :datetime
#  license_token         :text
#  rollback_detected_at  :datetime
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  installation_id       :string           not null
#  license_id            :string
#
# Indexes
#
#  index_installation_states_on_installation_id  (installation_id) UNIQUE
#
# Single row holding the identity and the installed license of an on-prem installation.
class InstallationState < ApplicationRecord
  validates :installation_id, presence: true

  def self.instance
    first || create_with_new_id
  rescue ActiveRecord::RecordNotUnique
    first
  end

  def self.create_with_new_id
    create!(installation_id: "inst_#{SecureRandom.uuid}")
  end
end
