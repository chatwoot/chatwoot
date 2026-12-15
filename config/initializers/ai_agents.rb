# frozen_string_literal: true

require 'agents'

Rails.application.config.after_initialize do
  # Llm::Config gives RubyLLM the provider credentials before each request.
  Agents.configure do |config|
    config.default_model = LlmConstants::DEFAULT_MODEL
    config.openai_protocol = :chat_completions
    config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
    config.debug = false
  end
rescue StandardError => e
  Rails.logger.error "Failed to configure AI Agents SDK: #{e.message}"
end
