module Enterprise::Integrations::GoogleTranslate::DetectLanguageService
  # When Captain auto translate is on, Captain detects the conversation language. A Google guess saved first would
  # stay, because Captain does not let a short message change the language.
  def perform
    return super unless captain_detects_language?

    Rails.logger.info("[AutoTranslate] Skipping Google language detection for conversation #{message.conversation_id}: Captain detects it")
    nil
  end

  private

  def captain_detects_language?
    account = hook.account
    account.auto_translate_enabled? && account.translation_service == 'captain'
  end
end
