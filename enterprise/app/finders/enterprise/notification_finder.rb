module Enterprise::NotificationFinder
  private

  def accessible_conversations
    return super if account_user&.custom_role_id.blank?

    Conversations::PermissionFilterService.new(super, current_user, current_account).perform
  end
end
