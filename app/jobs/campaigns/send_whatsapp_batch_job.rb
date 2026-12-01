class Campaigns::SendWhatsappBatchJob < ApplicationJob
  queue_as :low

  LOCK_TIMEOUT = 15.minutes

  def perform(campaign, cursor = 0)
    key = format(Redis::Alfred::WHATSAPP_CAMPAIGN_MUTEX, campaign_id: campaign.id)
    next_cursor = nil
    acquired = Redis::LockManager.new.with_lock(key, LOCK_TIMEOUT) do
      next_cursor = send_batch(campaign.reload, cursor)
    end

    self.class.perform_later(campaign, next_cursor) if acquired && next_cursor
  end

  private

  def send_batch(campaign, cursor)
    return nil if campaign.completed?

    next_cursor = Whatsapp::OneoffCampaignService.new(campaign: campaign).perform_batch(cursor)
    return next_cursor if next_cursor

    campaign.with_lock { campaign.completed! unless campaign.completed? }
    nil
  end
end
