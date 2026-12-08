class Platform::Api::V1::AccountUsersController < PlatformController
  before_action :set_resource
  before_action :validate_platform_app_permissible
  before_action :validate_user_permissible, only: [:create]

  def index
    render json: @resource.account_users
  end

  def create
    @account_user = @resource.account_users.find_or_initialize_by(user_id: account_user_params[:user_id])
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

  def validate_user_permissible
    user_id = account_user_params[:user_id]
    return if @resource.account_users.exists?(user_id: user_id)
    return if @platform_app.platform_app_permissibles.exists?(permissible_type: 'User', permissible_id: user_id)

    render json: { error: 'Non permissible resource' }, status: :unauthorized
  end

  def account_user_params
    params.permit(:user_id, :role)
  end
end
