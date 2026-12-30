class Captain::Tools::SendEmailVerificationCodeTool < Captain::Tools::BasePublicTool
  BOX_SHOWN = 'A 6-digit code was emailed to the customer, and they now see a box in the chat to enter it. That box is the ' \
              'reply for this turn, and the code is checked when they enter it there. If they type the code as a message ' \
              'instead, check it with the verify email code tool. If the code does not arrive, ask whether they want to ' \
              'talk to a support agent.'.freeze

  description 'Email a 6-digit verification code to the customer, to prove they own an email address before account-specific ' \
              'data is shared or changed. Confirm the exact email address with the customer before calling this.'
  parameter :email, type: 'string', description: 'The email address the customer confirmed they want the code sent to'

  def perform(tool_context, email:)
    conversation = find_conversation(tool_context.state)
    return failure_result('Email verification is not available in this conversation', tool_context.state) unless conversation

    log_tool_usage('send_email_verification_code', { conversation_id: conversation.id })

    case Captain::EmailVerification.new(conversation).send_code(email)
    when :sent then code_sent(conversation, email)
    when :already_verified then 'This email address is already verified for this customer. No code was sent. Continue with their request.'
    when :unavailable then 'Email verification is not available right now. Do not try again. Ask whether the customer wants a support agent.'
    when :rate_limited then 'Too many codes were sent recently. Do not try again now. Ask whether the customer wants to talk to a support agent.'
    else 'That is not a valid email address. Ask the customer for the correct email address.'
    end
  end

  private

  def code_sent(conversation, email)
    return sent_message(email) unless conversation.inbox.web_widget?

    Captain::EmailVerification::Prompt.show(conversation: conversation, assistant: @assistant, email: email.to_s.strip.downcase)
    BOX_SHOWN
  end

  def sent_message(email)
    minutes = Captain::EmailVerification::Code::TTL.in_minutes.to_i
    "A #{Captain::EmailVerification::CODE_LENGTH}-digit code was emailed to #{email.to_s.strip.downcase}. It expires in #{minutes} minutes. " \
      'Ask the customer to type the code here, then check it with the verify email code tool. ' \
      'If the code does not arrive, ask whether they want to talk to a support agent.'
  end
end
