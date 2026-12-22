# Zalo OA calls (Zalo Cloud Connect): permission to call a contact, and links customers open to call the OA.
class Api::V1::Accounts::Inboxes::ZaloCallsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  rescue_from(ZaloOa::CallConsent::InvalidRequest) { |error| render_could_not_create_error(error.message) }
  rescue_from(ZaloOa::Client::Error) do |error|
    render_could_not_create_error(I18n.t("errors.zalo_oa.call_consent.codes.#{error.code}", default: "Zalo #{error.code}: #{error.message}"))
  end

  def consent
    render json: call_consent.status
  end

  # Zalo charges the OA 440đ per request.
  def request_consent
    render json: call_consent.request(reason_code: params.require(:reason_code), call_type: params.require(:call_type))
  end

  # The number the agent's softphone dials to call this conversation's customer through Zalo, or why it cannot.
  def dial
    conversation = @inbox.conversations.find_by!(display_id: params.require(:conversation_id))
    render json: ZaloOa::CallDialer.new(conversation: conversation).perform
  end

  def call_center
    info = ZaloOa::Client.call_center_info(@inbox.channel.valid_access_token)
    render json: { branches: Array(info['branches']) }
  end

  def inbound_link
    link = ZaloOa::Client.inbound_call_link(@inbox.channel.valid_access_token, call_type: params.require(:call_type), branch_id: params[:branch_id])
    render json: { call_link: link['call_link'], qr_code: link['qr_code'], expires_at: (Time.current + link['ttl'].to_i.seconds).iso8601 }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
    authorize @inbox, :show?
  end

  def call_consent
    ZaloOa::CallConsent.new(inbox: @inbox, contact: Current.account.contacts.find(params.require(:contact_id)))
  end
end
