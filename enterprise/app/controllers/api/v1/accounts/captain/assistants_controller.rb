class Api::V1::Accounts::Captain::AssistantsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::Assistant) }

  before_action :set_assistant, only: [:show, :update, :destroy, :avatar, :playground, :metrics, :faq_stats, :summary, :drilldown]

  def index
    @assistants = account_assistants.ordered.with_attached_avatar.includes(:captain_inboxes)
    # One grouped count, so the Copilot settings page does not request faq_stats once per assistant
    @approved_response_counts = Captain::AssistantResponse.approved.where(assistant_id: @assistants.map(&:id)).group(:assistant_id).count
  end

  def show; end

  def create
    @assistant = account_assistants.create!(assistant_params)
  end

  def update
    @assistant.with_lock do
      permitted_params = assistant_params
      permitted_params[:config] = @assistant.config.merge(permitted_params[:config].to_h) if permitted_params[:config]

      @assistant.update!(permitted_params)
    end
  end

  def avatar
    @assistant.avatar.purge
    render :show
  end

  def destroy
    @assistant.destroy
    head :no_content
  end

  def playground
    request_id = playground_params[:request_id].presence || SecureRandom.uuid

    Captain::Playground::ResponseJob.perform_later(
      assistant: @assistant,
      user: Current.user,
      request_id: request_id,
      request: {
        message_content: playground_params[:message_content],
        message_history: message_history,
        playground_config: playground_configuration,
        playground_config_supplied: playground_configuration_supplied?
      }
    )

    render json: { request_id: request_id }, status: :accepted
  end

  def tools
    assistant = account_assistants.find(params[:assistant_id])
    @tools = assistant.available_agent_tools
  end

  def metrics
    render json: Captain::AssistantStatsBuilder.new(@assistant, params[:range], params[:timezone_offset]).metrics
  end

  def faq_stats
    builder = Captain::AssistantStatsBuilder.new(
      @assistant,
      suggestions_scope: Captain::FaqSuggestionFinder.new(Current.user, Current.account).perform
    )

    render json: builder.faq_stats
  end

  def summary
    window = Captain::AssistantStatsWindow.new(params[:range], params[:timezone_offset])
    result = cached_or_generated_summary(window, summary_stats)

    if result[:error]
      render json: { error: result[:error] }, status: :unprocessable_content
    else
      render json: { message: result[:message] }
    end
  end

  def drilldown
    return head :unprocessable_entity unless Captain::AssistantDrilldownBuilder.supported_metric?(params[:metric])

    render json: Captain::AssistantDrilldownBuilder.new(@assistant, drilldown_params).build
  end

  private

  def drilldown_params
    params.permit(:metric, :range, :timezone_offset, :page, :per_page)
  end

  def cached_or_generated_summary(window, stats)
    cache_key = summary_cache_key(window.range)
    cached = Rails.cache.read(cache_key)
    return cached if cached

    result = Captain::OverviewSummaryService.new(
      account: Current.account,
      assistant: @assistant,
      first_name: Current.user.name.to_s.split.first,
      stats: stats,
      period: window.period
    ).perform
    # Don't cache transient LLM/config failures, otherwise every reload returns 422 for the next hour.
    Rails.cache.write(cache_key, result, expires_in: 1.hour) unless result[:error]
    result
  end

  def summary_stats
    params.require(:stats).permit(
      conversations_handled: %i[current],
      hours_saved: %i[current],
      auto_resolution_rate: %i[current trend],
      handoff_rate: %i[current trend],
      reopen_rate: %i[current trend],
      knowledge: %i[coverage approved documents]
    ).to_h.deep_symbolize_keys
  end

  def summary_cache_key(range)
    "captain_overview_summary/#{@assistant.id}/#{Current.user.id}/#{range}/#{Date.current}"
  end

  def set_assistant
    @assistant = account_assistants.find(params[:id])
  end

  def account_assistants
    @account_assistants ||= Captain::Assistant.for_account(Current.account.id)
  end

  def assistant_params
    assistant_config_attributes = [
      :product_name, :feature_faq, :feature_memory, :feature_citation,
      :feature_contact_attributes, :feature_document_auto_sync, :welcome_message, :handoff_message,
      :resolution_message, :instructions, :temperature, :auto_resolve_mode,
      :response_window
    ]
    assistant_config_attributes += [:auto_resolve_after, :send_inactivity_resolution_message, :reply_after_handoff_outside_business_hours]

    permitted = params.require(:assistant).permit(:name, :description, :avatar,
                                                  config: assistant_config_attributes)

    # Handle array parameters separately to allow partial updates
    permitted[:response_guidelines] = params[:assistant][:response_guidelines] if params[:assistant].key?(:response_guidelines)

    permitted[:guardrails] = params[:assistant][:guardrails] if params[:assistant].key?(:guardrails)

    permit_audience_config(permitted)

    permitted
  end

  # The audience is a recursive condition tree that strong params can't whitelist by shape;
  # pass it through raw and let Captain::AudienceValidator enforce validity.
  def permit_audience_config(permitted)
    config = params[:assistant][:config]
    return unless config.try(:key?, :audience)

    audience = config[:audience]
    permitted[:config][:audience] = audience.respond_to?(:permit!) ? audience.permit!.to_h : audience
  end

  def playground_params
    params.require(:assistant).permit(
      :message_content, :request_id,
      message_history: [:role, :content, :agent_name],
      playground_config: [
        :knowledge_text,
        { scenario_ids: [], response_guidelines: [], guardrails: [],
          temporary_scenarios: [:client_id, :title, :description, :instruction] }
      ]
    )
  end

  def playground_configuration
    playground_params[:playground_config]&.to_h
  end

  def playground_configuration_supplied? = params.key?(:playground_config) || params[:assistant]&.key?(:playground_config)

  def message_history
    Array(playground_params[:message_history]).map do |message|
      {
        role: message[:role],
        content: message[:content],
        agent_name: message[:agent_name]
      }.compact
    end
  end
end
