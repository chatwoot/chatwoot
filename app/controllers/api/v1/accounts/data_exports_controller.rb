class Api::V1::Accounts::DataExportsController < Api::V1::Accounts::BaseController
  PAGE_SIZE = 25

  wrap_parameters format: []

  before_action :set_data_export, only: [:show, :download, :rerun]
  before_action :check_authorization

  rescue_from DataExports::InvalidOptions, with: :invalid_export

  def index
    history = policy_scope(Current.account.data_exports)
    history = history.where(id: ...before_id) if params.key?(:before_id)
    page = history.order(id: :desc).preload(:initiated_by, :export_file_attachment).limit(PAGE_SIZE + 1).to_a
    @has_more = page.size > PAGE_SIZE
    @data_exports = page.first(PAGE_SIZE)
  end

  def show; end

  def create
    @data_export = creation_service(request.request_parameters).perform
    render :show
  end

  def rerun
    previous = @data_export
    previous.with_lock do
      if previous.pending? || previous.processing?
        raise DataExports::InvalidOptions, 'This export is still running.' unless previous.stalled?

        previous.update!(status: :failed, completed_at: Time.current, active_run_id: nil,
                         error_message: 'The stalled export was replaced by a new export.')
      end
    end
    @data_export = creation_service(previous.export_options).perform
    render :show
  end

  def download
    return head :not_found unless @data_export.downloadable?

    ActiveStorage::Current.set(url_options: { host: request.base_url }) do
      render json: { download_url: @data_export.export_file.url(disposition: :attachment, expires_in: 5.minutes) }
    end
  end

  private

  def before_id
    cursor = Integer(params[:before_id], 10, exception: false)
    raise DataExports::InvalidOptions, 'before_id must be a positive export ID.' unless cursor&.positive?

    cursor
  end

  def set_data_export
    @data_export = Current.account.data_exports.find(params[:id])
  end

  def check_authorization
    authorize(@data_export || DataExport)
  end

  def creation_service(options)
    DataExports::CreationService.new(account: Current.account, initiated_by: Current.user, options: options)
  end

  def invalid_export(error)
    render json: { message: error.message }, status: :unprocessable_entity
  end
end
