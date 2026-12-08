# frozen_string_literal: true

# Langfuse prices each usage key separately and expects the keys not to overlap. RubyLLM leaves prompt cache
# reads and writes out of tokens.input, so they need their own keys or Langfuse never prices them. Reasoning
# tokens are part of the output count, so they are split out of it to show how much of the output was reasoning.
module Integrations::LlmUsageDetails
  def self.attributes(tokens)
    build(input: tokens.input, cache_read: tokens.cache_read, cache_write: tokens.cache_write,
          output: tokens.output, reasoning: tokens.thinking)
  end

  # Raw OpenAI usage counts cache reads and writes inside the input total, so they are split out here the same
  # way RubyLLM does it.
  def self.from_api_usage(usage)
    return {} if usage.blank?

    details = usage['prompt_tokens_details'] || usage['input_tokens_details'] || {}
    cached = details['cached_tokens']
    cache_write = details['cache_write_tokens']
    input = usage['prompt_tokens'] || usage['input_tokens']
    input = [input - cached.to_i - cache_write.to_i, 0].max if input
    output, reasoning = api_output_tokens(usage)
    build(input: input, cache_read: cached, cache_write: cache_write, output: output, reasoning: reasoning)
  end

  # Chat Completions and Responses name the output counts differently. Both count reasoning inside the output total.
  def self.api_output_tokens(usage)
    output = usage['completion_tokens'] || usage['output_tokens']
    reasoning = usage.dig('completion_tokens_details', 'reasoning_tokens') || usage.dig('output_tokens_details', 'reasoning_tokens')
    [output, reasoning]
  end

  # The usage summary that services return with a RubyLLM response. Like RubyLLM, prompt_tokens leaves out cached input.
  def self.usage_hash(tokens)
    {
      'prompt_tokens' => tokens.input,
      'completion_tokens' => tokens.output,
      'total_tokens' => (tokens.input || 0) + (tokens.output || 0),
      'reasoning_tokens' => tokens.thinking
    }.compact
  end

  def self.build(input:, cache_read:, cache_write:, output:, reasoning:)
    output = [output - reasoning.to_i, 0].max if output
    details = {
      'input' => input,
      'input_cached_tokens' => cache_read,
      'input_cache_write_tokens' => cache_write,
      'output' => output,
      'output_reasoning_tokens' => reasoning
    }.compact
    return {} if details.empty?

    { Integrations::LlmInstrumentationConstants::ATTR_LANGFUSE_OBSERVATION_USAGE_DETAILS => details.to_json }
  end
  private_class_method :build, :api_output_tokens
end
