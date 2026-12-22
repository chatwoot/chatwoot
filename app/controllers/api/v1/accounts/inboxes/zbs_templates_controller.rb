class Api::V1::Accounts::Inboxes::ZbsTemplatesController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  rescue_from(ZaloOa::Client::Error) { |error| render_could_not_create_error(error.zbs_description) }

  def index
    render json: templates_payload
  end

  def sync
    ZaloOa::Zbs::TemplateSyncService.new(channel: @inbox.channel).perform
    render json: templates_payload
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
    authorize @inbox, :show?
  end

  def templates_payload
    { templates: @inbox.channel.zbs_templates, synced_at: @inbox.channel.zbs_templates_synced_at }
  end
end
