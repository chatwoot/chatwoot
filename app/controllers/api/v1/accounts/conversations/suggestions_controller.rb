class Api::V1::Accounts::Conversations::SuggestionsController < Api::V1::Accounts::Conversations::BaseController
  FEATURE = 'captain_classifier'.freeze

  before_action :ensure_feature_enabled

  def labels
    render json: { labels: classifier.labels }
  end

  def priority
    render json: classifier.priority
  end

  def canned_responses
    suggestions = Captain::CannedResponseSuggestionService.new(
      account: Current.account, conversation: @conversation, user: Current.user
    ).perform
    render json: { canned_responses: suggestions }
  end

  private

  def ensure_feature_enabled
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?(FEATURE)
  end

  def classifier
    Captain::ConversationClassifierService.new(conversation: @conversation)
  end
end

Api::V1::Accounts::Conversations::SuggestionsController.prepend_mod_with('Api::V1::Accounts::Conversations::SuggestionsController')
