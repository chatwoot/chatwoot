# Checks the code a visitor entered in the widget's code box, and gives the turn back to Captain once it is verified.
class Captain::EmailVerification::PromptJob < ApplicationJob
  queue_as :default

  def perform(message)
    conversation = message.conversation
    prompt = Captain::EmailVerification::Prompt.new(message)
    verification = Captain::EmailVerification.new(conversation)

    case verification.verify(prompt.code)
    when :verified
      captain_replies = conversation.pending? && conversation.inbox.captain_active?
      prompt.verified(verification.verified_email, awaiting_reply: captain_replies)
      Captain::Conversation::ResponseBuilderJob.perform_later(conversation, conversation.inbox.captain_assistant) if captain_replies
    when :invalid_code
      attempts_left = verification.attempts_left
      attempts_left.zero? ? prompt.expired : prompt.wrong_code(attempts_left)
    else
      prompt.expired
    end
  end
end
