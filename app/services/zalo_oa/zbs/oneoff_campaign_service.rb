# Sends a one-off campaign's ZBS template to every contact in its audience labels. Each send is an
# ordinary ZBS message in the contact's Zalo OA conversation, so delivery, failures and replies show
# up there exactly like a template an agent sent by hand.
class ZaloOa::Zbs::OneoffCampaignService
  pattr_initialize [:campaign!]

  def perform
    audience.find_each { |contact| send_to(contact) }
    campaign.completed!
  end

  private

  def audience
    label_ids = campaign.audience.select { |item| item['type'] == 'Label' }.pluck('id')
    campaign.account.contacts.tagged_with(campaign.account.labels.where(id: label_ids).pluck(:title), any: true)
  end

  def send_to(contact)
    ZaloOa::Zbs::SendTemplateService.new(
      inbox: campaign.inbox,
      contact: contact,
      template_id: campaign.template_params['template_id'],
      template_data: render_template_data(contact),
      sender: campaign.sender,
      campaign: campaign
    ).perform
  rescue ZaloOa::Zbs::SendTemplateService::InvalidRequest => e
    Rails.logger.info("[ZBS] campaign #{campaign.id} skipped contact #{contact.id}: #{e.message}")
  end

  # Parameter values may use liquid, e.g. {{contact.name}}.
  def render_template_data(contact)
    liquid = Liquid::CampaignTemplateService.new(campaign: campaign, contact: contact)
    campaign.template_params.fetch('template_data', {}).transform_values { |value| liquid.call(value.to_s) }
  end
end
