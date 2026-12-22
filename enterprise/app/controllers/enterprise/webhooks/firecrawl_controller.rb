class Enterprise::Webhooks::FirecrawlController < ActionController::API
  before_action :validate_token

  def process_payload
    Tekomi::Tools::FirecrawlParserJob.perform_later(assistant_id: assistant.id, payload: payload) if crawl_page_event?

    head :ok
  end

  private

  include Tekomi::FirecrawlHelper

  def payload
    permitted_params[:data]&.first&.to_h
  end

  def validate_token
    supplied_token = permitted_params[:token]
    expected_token = assistant_token

    return if expected_token.present? && supplied_token.present? && ActiveSupport::SecurityUtils.secure_compare(expected_token, supplied_token)

    render json: { error: 'Invalid access_token' }, status: :unauthorized
  end

  def assistant
    @assistant ||= Tekomi::Assistant.find(permitted_params[:assistant_id])
  end

  def assistant_token
    generate_firecrawl_token(assistant.id, assistant.account)
  end

  def crawl_page_event?
    permitted_params[:type] == 'crawl.page'
  end

  def permitted_params
    params.permit(
      :type,
      :assistant_id,
      :token,
      :success,
      :id,
      :metadata,
      :format,
      :firecrawl,
      data: [:markdown, { metadata: {} }]
    )
  end
end
