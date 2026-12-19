class Campaigns::SendWhatsappBatchJob < ApplicationJob
  queue_as :low

  LOCK_TIMEOUT = 15.minutes

  def perform(campaign, cursor = 0)
    key = format(Redis::Alfred::WHATSAPP_CAMPAIGN_MUTEX, campaign_id: campaign.id)
    next_cursor = nil
    Redis::LockManager.new.with_lock(key, LOCK_TIMEOUT) do
      next_cursor = send_batch(campaign.reload, cursor)
    end

    # Enqueue after the lock is released. The continuation can start on another
    # worker immediately, and with_lock drops it while this job still holds the mutex.
    self.class.perform_later(campaign, next_cursor) if next_cursor
  end

  private

  def send_batch(campaign, cursor)
    return if campaign.completed?

    next_cursor = Whatsapp::OneoffCampaignService.new(campaign: campaign).perform_batch(cursor)
    campaign.with_lock { campaign.completed! unless campaign.completed? } if next_cursor.nil?
    next_cursor
  end
end
