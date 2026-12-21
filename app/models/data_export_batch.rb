# == Schema Information
#
# Table name: data_export_batches
#
#  id               :bigint           not null, primary key
#  completed_at     :datetime
#  conversation_ids :bigint           is an Array
#  group_position   :integer          not null
#  page_position    :integer          not null
#  start_cursor     :jsonb
#  storage_prefix   :string
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  data_export_id   :bigint           not null
#  run_id           :string           not null
#
# Indexes
#
#  index_data_export_batches_on_run_and_position  (data_export_id,run_id,group_position,page_position) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (data_export_id => data_exports.id) ON DELETE => cascade
#
class DataExportBatch < ApplicationRecord
  belongs_to :data_export

  scope :for_run, ->(export, run_id) { where(data_export_id: export.id, run_id: run_id) }
  scope :ordered, -> { order(:group_position, :page_position) }
  scope :unfinished, -> { where(completed_at: nil) }

  def group_ids
    return conversation_ids if page_position.zero?

    self.class.find_by!(data_export_id: data_export_id, run_id: run_id, group_position: group_position, page_position: 0).conversation_ids
  end

  # The caller uploads to its own prefix before committing. Only the winner owns the fragments.
  def commit_page!(prefix:, next_cursor:, finished_count:, skipped_count: 0)
    data_export.with_lock do
      return false unless data_export.owns_run?(run_id) && lock!.completed_at.nil?

      update!(storage_prefix: prefix, completed_at: Time.current)
      create_continuation!(next_cursor) if next_cursor
      data_export.update!(processed_records: data_export.processed_records + finished_count, total_records: data_export.total_records - skipped_count,
                          updated_at: Time.current)
    end
    true
  end

  private

  def create_continuation!(cursor)
    self.class.create!(data_export: data_export, run_id: run_id, group_position: group_position, page_position: page_position + 1,
                       start_cursor: cursor)
  end
end
