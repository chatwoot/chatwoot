# The RubyLLM registry models Captain can run besides the ones config/llm.yml lists.
# A registry model is named "provider:model_id", because the same model ID can exist under several providers.
module Llm::Registry
  # Captain features send images, call tools, and read structured output.
  REQUIRED_CAPABILITIES = %w[function_calling structured_output].freeze

  class << self
    # Returns nil for anything that is not a registry reference, such as a config/llm.yml ID or a custom model name.
    def find(reference)
      provider, model_id = reference.to_s.split(':', 2)
      return if model_id.blank?

      RubyLLM.models.find(model_id, provider: provider)
    rescue RubyLLM::ModelNotFoundError
      nil
    end

    def reference(model)
      "#{model.provider}:#{model.id}"
    end

    # Leaves out alias entries, which RubyLLM resolves to another model ID.
    def models
      @models ||= RubyLLM.models.chat_models.all.select { |model| usable?(model) && find(reference(model))&.id == model.id }
    end

    # OpenAI models stay on the config/llm.yml list, which carries their reasoning and temperature settings.
    def usable?(model)
      return false unless model.type.to_s == 'chat' && Llm::Models.providers.key?(model.provider) && model.provider != 'openai'
      return false unless RubyLLM::Provider.providers.key?(model.provider.to_sym)

      model.modalities.input.include?('image') && (REQUIRED_CAPABILITIES - model.capabilities).empty?
    end
  end
end
