class Campaigns::SendWhatsappBatchJob < ApplicationJob
  queue_as :low

  LOCK_TIMEOUT = 15.minutes

  def perform(campaign, cursor = 0)
    key = format(Redis::Alfred::WHATSAPP_CAMPAIGN_MUTEX, campaign_id: campaign.id)
    next_cursor = nil

    Redis::LockManager.new.with_lock(key, LOCK_TIMEOUT) do
      next_cursor = send_batch(campaign.reload, cursor)
    end

    # Enqueue only after the lock is released. A continuation enqueued inside the
    # block can be picked up by another worker while the key is still held; that
    # worker then fails to acquire the lock and drops its batch, stalling the
    # campaign. See issue #16850.
    self.class.perform_later(campaign, next_cursor) if next_cursor
  end

  private

  def send_batch(campaign, cursor)
    return if campaign.completed?

    next_cursor = Whatsapp::OneoffCampaignService.new(campaign: campaign).perform_batch(cursor)
    campaign.with_lock { campaign.completed! unless campaign.completed? } unless next_cursor

    next_cursor
  end
end
