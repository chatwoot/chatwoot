class Api::V1::Accounts::CannedResponsesController < Api::V1::Accounts::BaseController
  before_action :fetch_canned_response, only: [:update, :destroy]
  before_action :validate_files, only: [:create, :update]

  def index
    @canned_responses = canned_responses.with_attached_files
  end

  def create
    @canned_response = Current.account.canned_responses.new(canned_response_params.merge(created_by: Current.user))
    @canned_response.save!
  end

  def update
    @canned_response.assign_attributes(canned_response_params)
    @canned_response.created_by = Current.user if @canned_response.visibility_changed?
    @canned_response.save!
  end

  def destroy
    @canned_response.destroy!
    head :ok
  end

  private

  def fetch_canned_response
    @canned_response = visible_canned_responses.find(params[:id])
  end

  def validate_files
    return unless params.key?(:files)
    return if params[:files].is_a?(Array) && file_blobs.all?

    render_could_not_create_error(I18n.t('errors.attachments.invalid'))
  end

  def canned_response_params
    permitted = params.require(:canned_response).permit(:short_code, :content, :visibility)
    params.key?(:files) ? permitted.merge(files: file_blobs) : permitted
  end

  # An id that matches no upload this account can use resolves to nil.
  # One id past the limit is enough for the model to reject the list.
  def file_blobs
    @file_blobs ||= params[:files].uniq.first(Message::NUMBER_OF_PERMITTED_ATTACHMENTS + 1).map do |signed_id|
      AccountBlobFinder.new(Current.account).find_signed(signed_id)
    end
  end

  def canned_responses
    if params[:search]
      search = params[:search].delete("\0")
      pattern = PersianSearchPattern.build(search)
      table = CannedResponse.arel_table
      visible_canned_responses
        .where(Search::RegexCondition.build(pattern, table[:short_code], table[:content]))
        .order_by_search(search)

    else
      visible_canned_responses
    end
  end

  def visible_canned_responses
    Current.account.canned_responses.visible_to(Current.user)
  end
end
