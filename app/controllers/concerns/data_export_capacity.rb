module DataExportCapacity
  extend ActiveSupport::Concern

  included do
    around_action :handle_export_capacity
  end

  private

  def handle_export_capacity
    yield
  rescue DataExports::Admission::CapacityExceeded
    @capacity = DataExports::Admission.new(Current.account).capacity
    @data_exports = policy_scope(Current.account.data_exports).active.order(id: :desc).preload(:initiated_by).limit(DataExports::Admission::LIMIT)
    @has_more = false
    @error_code = 'export_limit_reached'
    render 'api/v1/accounts/data_exports/index', formats: [:json], status: :conflict
  end
end
