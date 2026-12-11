class Inboxes::SyncEmailAliasesJob < ApplicationJob
  queue_as :low

  def perform(channel)
    return unless channel.google?
    return if channel.account.suspended?
    return if channel.reauthorization_required?

    Google::SyncEmailAliasesService.new(channel: channel).perform
  end
end
