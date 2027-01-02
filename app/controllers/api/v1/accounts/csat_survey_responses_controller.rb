class Api::V1::Accounts::CsatSurveyResponsesController < Api::V1::Accounts::BaseController
  include Sift
  include DateRangeHelper

  RESULTS_PER_PAGE = 25

  before_action :check_authorization
  before_action :set_csat_survey_responses, only: [:index, :metrics, :download]
  before_action :set_current_page, only: [:index]
  before_action :set_current_page_surveys, only: [:index]
  before_action :set_total_sent_messages_count, only: [:metrics]

  sort_on :created_at, type: :datetime

  def index; end

  def metrics
    @total_count = @csat_survey_responses.count
    @ratings_count = @csat_survey_responses.group(:rating).count
  end

  def download
    response.headers['Content-Type'] = 'text/csv'
    response.headers['Content-Disposition'] = 'attachment; filename=csat_report.csv'
    render layout: false, template: 'api/v1/accounts/csat_survey_responses/download', formats: [:csv]
  end

  private

  def set_total_sent_messages_count
    messages = sent_surveys
    messages = messages.joins(:conversation) if params[:team_id].present? || params[:user_ids].present?
    messages = messages.where(conversations: { team_id: params[:team_id] }) if params[:team_id].present?
    messages = surveys_for_agents(messages, params[:user_ids]) if params[:user_ids].present?

    @total_sent_messages_count = messages.count
  end

  def sent_surveys
    messages = Current.account.messages.input_csat
    messages = messages.where(created_at: range) if range.present?
    messages = messages.where(inbox_id: params[:inbox_id]) if params[:inbox_id].present?
    messages
  end

  def surveys_for_agents(messages, agent_ids)
    surveys = messages.left_joins(:csat_survey_response)
    answered = surveys.where(csat_survey_responses: { assigned_agent_id: agent_ids })
    pending = surveys.where(csat_survey_responses: { id: nil }, conversations: { assignee_id: agent_ids })

    answered.or(pending)
  end

  def set_csat_survey_responses
    base_query = Current.account.csat_survey_responses.includes([:conversation, :assigned_agent, :contact])
    @csat_survey_responses = filtrate(base_query).filter_by_created_at(range)
                                                 .filter_by_assigned_agent_id(params[:user_ids])
                                                 .filter_by_inbox_id(params[:inbox_id])
                                                 .filter_by_team_id(params[:team_id])
                                                 .filter_by_rating(params[:rating])
  end

  def set_current_page_surveys
    @csat_survey_responses = @csat_survey_responses.page(@current_page).per(RESULTS_PER_PAGE)
  end

  def set_current_page
    @current_page = params[:page] || 1
  end
end

Api::V1::Accounts::CsatSurveyResponsesController.prepend_mod_with('Api::V1::Accounts::CsatSurveyResponsesController')
