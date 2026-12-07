class Api::V1::Accounts::NotificationsController < Api::V1::Accounts::BaseController
  RESULTS_PER_PAGE = 15
  include DateRangeHelper

  before_action :fetch_notification, only: [:update, :destroy, :snooze, :unread]
  before_action :ensure_conversation_access, only: [:update, :snooze, :unread]
  before_action :set_primary_actor, only: [:read_all]
  before_action :set_current_page, only: [:index]

  def index
    @notifications = notification_finder.notifications
    @accessible_conversation_ids = accessible_conversation_ids(@notifications)
    @unread_count = notification_finder.unread_count
    @count = notification_finder.count
  end

  def read_all
    # rubocop:disable Rails/SkipsModelValidations
    if @primary_actor
      current_user.notifications.where(account_id: current_account.id, primary_actor: @primary_actor, read_at: nil)
                  .update_all(read_at: DateTime.now.utc)
    else
      current_user.notifications.where(account_id: current_account.id, read_at: nil).update_all(read_at: DateTime.now.utc)
    end
    # rubocop:enable Rails/SkipsModelValidations
    head :ok
  end

  def update
    @notification.update(read_at: DateTime.now.utc)
    render json: @notification
  end

  def unread
    @notification.update(read_at: nil)
    render json: @notification
  end

  def destroy
    @notification.destroy
    head :ok
  end

  def destroy_all
    if params[:type] == 'read'
      ::Notification::DeleteNotificationJob.perform_later(Current.user, Current.account, type: :read)
    else
      ::Notification::DeleteNotificationJob.perform_later(Current.user, Current.account, type: :all)
    end
    head :ok
  end

  def unread_count
    @unread_count = notification_finder.unread_count
    render json: @unread_count
  end

  def snooze
    updated_meta = (@notification.meta || {}).merge('last_snoozed_at' => nil)
    @notification.update(snoozed_until: parse_date_time(params[:snoozed_until].to_s), meta: updated_meta) if params[:snoozed_until]
    render json: @notification
  end

  private

  def set_primary_actor
    return unless params[:primary_actor_type]
    return unless Notification::PRIMARY_ACTORS.include?(params[:primary_actor_type])

    @primary_actor = params[:primary_actor_type].safe_constantize.where(account_id: Current.account.id).find(params[:primary_actor_id])
    raise ActiveRecord::RecordNotFound unless primary_actor_accessible?(params[:primary_actor_type], @primary_actor.id)
  end

  def fetch_notification
    @notification = current_user.notifications.where(account_id: Current.account.id).find(params[:id])
  end

  def ensure_conversation_access
    raise ActiveRecord::RecordNotFound unless primary_actor_accessible?(@notification.primary_actor_type, @notification.primary_actor_id)
  end

  def primary_actor_accessible?(primary_actor_type, primary_actor_id)
    primary_actor_type != 'Conversation' || notification_finder.conversation_accessible?(primary_actor_id)
  end

  def accessible_conversation_ids(notifications)
    conversation_ids = notifications.filter_map { |notification| notification.primary_actor_id if notification.primary_actor_type == 'Conversation' }
    notification_finder.accessible_conversation_ids(conversation_ids.uniq).to_set
  end

  def set_current_page
    @current_page = params[:page] || 1
  end

  def notification_finder
    @notification_finder ||= NotificationFinder.new(Current.user, Current.account, params)
  end
end
