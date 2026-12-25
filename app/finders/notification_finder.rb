class NotificationFinder
  attr_reader :current_user, :current_account, :params

  RESULTS_PER_PAGE = 15

  def initialize(current_user, current_account, params = {})
    @current_user = current_user
    @current_account = current_account
    @params = params
    set_up
  end

  def notifications
    @notifications.page(current_page).per(RESULTS_PER_PAGE).order(last_activity_at: sort_order)
  end

  def unread_count
    if type_included?('read')
      # If we're including read notifications, filter to unread
      @notifications.where(read_at: nil).count
    else
      # Already filtered to unread notifications, just count
      @notifications.count
    end
  end

  def count
    @notifications.count
  end

  def accessible_conversation_ids(conversation_ids)
    return conversation_ids if conversation_ids.blank? || all_conversations_accessible?

    accessible_conversations.where(id: conversation_ids).pluck(:id)
  end

  def conversation_accessible?(conversation_id)
    accessible_conversation_ids([conversation_id]).include?(conversation_id)
  end

  private

  def set_up
    find_all_notifications
    filter_snoozed_notifications
    filter_read_notifications
  end

  def find_all_notifications
    @notifications = current_user.notifications.where(account_id: @current_account.id)
    exclude_notifications_with_missing_primary_actor
  end

  # A notification whose conversation has been deleted (e.g. by a contact merge) is an
  # orphan: its primary_actor no longer exists and rendering it raises, which takes down
  # the whole notifications index for the user. Keep such rows out of the feed and counts.
  def exclude_notifications_with_missing_primary_actor
    @notifications = @notifications.where(
      "NOT (notifications.primary_actor_type = 'Conversation' AND NOT EXISTS " \
      '(SELECT 1 FROM conversations WHERE conversations.id = notifications.primary_actor_id))'
    )
  end

  def all_conversations_accessible?
    account_user&.administrator?
  end

  def accessible_conversations
    conversations = @current_account.conversations
    return conversations if account_user&.administrator?

    conversations.where(inbox_id: current_user.inboxes.where(account_id: @current_account.id).select(:id))
                 .or(conversations.where(team_id: current_user.teams.where(account_id: @current_account.id).select(:id)))
  end

  def account_user
    @account_user ||= @current_account.account_users.find_by(user_id: current_user.id)
  end

  def filter_snoozed_notifications
    @notifications = @notifications.where(snoozed_until: nil) unless type_included?('snoozed')
  end

  def filter_read_notifications
    @notifications = @notifications.where(read_at: nil) unless type_included?('read')
  end

  def type_included?(type)
    (params[:includes] || []).include?(type)
  end

  def current_page
    params[:page] || 1
  end

  def sort_order
    params[:sort_order] || :desc
  end
end

NotificationFinder.prepend_mod_with('NotificationFinder')
