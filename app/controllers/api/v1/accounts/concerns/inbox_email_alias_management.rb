module Api::V1::Accounts::Concerns::InboxEmailAliasManagement
  extend ActiveSupport::Concern

  def sync_email_aliases
    return head :not_found unless @inbox.email? && @inbox.channel.google?

    Google::SyncEmailAliasesService.new(channel: @inbox.channel).perform
    render :show
  rescue Google::SyncEmailAliasesService::SyncFailed => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
    render status: :unprocessable_entity, json: { error: 'Could not fetch send-as addresses from Gmail' }
  end
end
