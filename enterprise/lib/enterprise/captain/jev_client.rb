module Enterprise::Captain::JevClient
  def call(body:, &)
    ConversationMonitors::Usage.new(@account_id).reserve! if @shared_quota
    super
  end
end
