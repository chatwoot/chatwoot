module Enterprise::Integrations::GoogleTranslate::DetectLanguageService
  # When Captain auto translate is on for the conversation, Captain detects its language. A Google guess saved first
  # would stay, because Captain does not let a short message change the language.
  def perform
    return super unless captain_detects_language?

    Rails.logger.info("[AutoTranslate] Skipping Google language detection for conversation #{message.conversation_id}: Captain detects it")
    nil
  end

  private

  # Captain detects only in conversations where auto translate is on, so a conversation that turned it off keeps Google.
  def captain_detects_language?
    message.conversation.auto_translate_enabled? && hook.account.translation_service == 'captain'
  end
end
