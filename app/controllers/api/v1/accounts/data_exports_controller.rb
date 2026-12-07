class Api::V1::Accounts::DataExportsController < Api::V1::Accounts::BaseController
  include DataExportCapacity

  PAGE_SIZE = 25

  wrap_parameters format: []

  before_action :set_data_export, only: [:show, :download, :rerun, :retry]
  before_action :check_authorization

  rescue_from DataExports::InvalidOptions, with: :invalid_export

  def index
    history = export_history
    history = history.where(id: ...before_id) if params.key?(:before_id)
    page = history.order(id: :desc).preload(:initiated_by, export_file_attachment: :blob).limit(PAGE_SIZE + 1).to_a
    @has_more = page.size > PAGE_SIZE
    @data_exports = page.first(PAGE_SIZE)
  end

  def show; end

  def create
    options = request.request_parameters
    type = options.fetch('data_type', 'contacts')
    options = options.except('data_type') if type == 'contacts'
    @data_export = creation_service(options, type).perform
    render :show
  end

  def preview
    options = DataExports::Conversations::Options.new(account: Current.account, options: request.request_parameters).validate!
    ids = DataExports::Conversations::Selection.new(account: Current.account, filters: options.filters).scope.limit(5).pluck(:id)
    rows = DataExports::Conversations::Rows.new(account: Current.account, columns: options.columns).for_ids(ids)
    render json: { file_format: options.include_message_history? ? 'zip' : 'csv', rows: rows }
  end

  def retry
    @data_export = DataExports::Admission.new(Current.account).retry!(@data_export)
    DataExports::CreationService.enqueue(@data_export)
    render :show
  rescue DataExports::Admission::RetryUnavailable
    render json: { code: 'export_retry_unavailable' }, status: :conflict
  end

  def rerun
    previous = @data_export
    raise DataExports::InvalidOptions, 'Run again is available for contact exports only.' unless previous.data_type == 'contacts'

    Current.account.with_lock do
      previous.lock!
      if previous.pending? || previous.processing?
        raise DataExports::InvalidOptions, 'This export is still running.' unless previous.stalled?

        previous.update!(status: :failed, completed_at: Time.current, active_run_id: nil,
                         error_message: 'The stalled export was replaced by a new export.')
      end
      @data_export = creation_service(previous.export_options, 'contacts').perform
    end
    render :show
  end

  def download
    return head :not_found unless @data_export.downloadable?

    ActiveStorage::Current.set(url_options: { host: request.base_url }) do
      render json: { download_url: @data_export.export_file.url(disposition: :attachment, expires_in: @data_export.download_expires_in) }
    end
  end

  private

  def export_history
    history = policy_scope(Current.account.data_exports)
    return history unless params.key?(:status)

    raise DataExports::InvalidOptions, 'Unsupported export status filter.' unless params[:status] == 'active'

    @capacity = DataExports::Admission.new(Current.account).capacity
    history.active
  end

  def before_id
    cursor = Integer(params[:before_id], 10, exception: false)
    raise DataExports::InvalidOptions, 'before_id must be a positive export ID.' unless cursor&.positive?

    cursor
  end

  def set_data_export
    @data_export = Current.account.data_exports.find(params[:id])
  end

  def check_authorization
    return authorize(DataExport, :preview?) if action_name == 'create' && request.request_parameters['data_type'] == 'conversations'

    authorize(@data_export || DataExport)
  end

  def creation_service(options, type)
    DataExports::CreationService.new(account: Current.account, initiated_by: Current.user, options: options, type: type)
  end

  def invalid_export(error)
    render json: { message: error.message }, status: :unprocessable_entity
  end
end
