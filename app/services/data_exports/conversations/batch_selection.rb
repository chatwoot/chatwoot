class DataExports::Conversations::BatchSelection
  GROUP_SIZE = 100

  def initialize(export, run_id)
    @export = export
    @run_id = run_id
  end

  def prepare!
    # All keyset pages must see the same matching IDs. A crash rolls back both the groups and the claim.
    @export.with_lock(isolation: :repeatable_read) do
      next unless @export.active_run_id == @run_id && @export.pending?

      raise Pundit::NotAuthorizedError unless @export.requester_authorized?

      total = stage_groups
      @export.update!(status: :processing, started_at: Time.current, total_records: total)
    end
  end

  private

  def stage_groups
    filters = @export.export_options.fetch('filters')
    selection = DataExports::Conversations::Selection.new(account: @export.account, filters: filters)
    total = 0
    group = 0
    DataExports::Conversations::RecordCursor.each_page(selection.scope.select(:id, :created_at), size: GROUP_SIZE, order: :desc) do |records|
      DataExportBatch.create!(data_export: @export, run_id: @run_id, group_position: group, page_position: 0, conversation_ids: records.map(&:id))
      total += records.size
      group += 1
    end
    total
  end
end
