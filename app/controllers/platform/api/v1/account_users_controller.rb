class Platform::Api::V1::AccountUsersController < PlatformController
  before_action :set_resource
  before_action :validate_platform_app_permissible

  def index
    render json: @resource.account_users
  end

  def create
    @account_user = @resource.account_users.find_or_initialize_by(user_id: account_user_params[:user_id])
    return render_non_permissible if @account_user.new_record? && account_user_params[:user_id].present? && !platform_app_user?

    @account_user.update!(account_user_params)
    render json: @account_user
  end

  def destroy
    @resource.account_users.find_by(user_id: account_user_params[:user_id])&.destroy!
    head :ok
  end

  private

  def set_resource
    @resource = Account.find(params[:account_id])
  end

  def platform_app_user?
    @platform_app.platform_app_permissibles.exists?(permissible_type: 'User', permissible_id: account_user_params[:user_id])
  end

  def render_non_permissible
    render json: { error: 'Non permissible resource' }, status: :unauthorized
  end

  def account_user_params
    params.permit(:user_id, :role)
  end
end
