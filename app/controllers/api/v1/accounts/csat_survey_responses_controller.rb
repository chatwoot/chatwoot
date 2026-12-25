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
    @csat_messages = Current.account.messages.input_csat
    @csat_messages = @csat_messages.where(created_at: range) if range.present?
    @csat_messages = @csat_messages.where(inbox_id: params[:inbox_id]) if params[:inbox_id].present?
    @total_sent_messages_count = sent_messages_count
  end

  def sent_messages_count
    messages = @csat_messages
    messages = messages.joins(:conversation) if params[:team_id].present? || params[:user_ids].present?
    messages = messages.where(conversations: { team_id: params[:team_id] }) if params[:team_id].present?

    return messages.count if params[:user_ids].blank?

    # Answered surveys stay attributed to the agent recorded on the response,
    # so reassigning the conversation later cannot move a response out of that
    # agent's sent count. Pending surveys follow the conversation's assignee.
    answered = messages.joins(:csat_survey_response)
                       .where(csat_survey_responses: { assigned_agent_id: params[:user_ids] })
                       .count
    unanswered = messages.where.missing(:csat_survey_response)
                         .where(conversations: { assignee_id: params[:user_ids] })
                         .count
    answered + unanswered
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
