# frozen_string_literal: true

# Langfuse prices each usage key separately and expects the keys not to overlap. RubyLLM leaves prompt cache
# reads and writes out of tokens.input, so they need their own keys or Langfuse never prices them.
module Integrations::LlmUsageDetails
  def self.attributes(tokens)
    details = {
      'input' => tokens.input,
      'input_cached_tokens' => tokens.cache_read,
      'input_cache_write_tokens' => tokens.cache_write,
      'output' => tokens.output
    }.compact
    return {} if details.empty?

    { Integrations::LlmInstrumentationConstants::ATTR_LANGFUSE_OBSERVATION_USAGE_DETAILS => details.to_json }
  end
end
