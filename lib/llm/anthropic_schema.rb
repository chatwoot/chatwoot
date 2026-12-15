# Anthropic's structured output API rejects numeric limits, string length limits, and array size limits other than a
# minItems of 0 or 1. This moves those limits into each field's description, as Anthropic's own SDKs do.
# https://platform.claude.com/docs/en/build-with-claude/structured-outputs#json-schema-limitations
module Llm::AnthropicSchema
  UNSUPPORTED_KEYWORDS = %w[minimum maximum exclusiveMinimum exclusiveMaximum multipleOf minLength maxLength maxItems].freeze
  # Their keys are field names, not schema keywords.
  FIELD_MAPS = %w[properties $defs definitions].freeze

  class << self
    def from(schema)
      schema_instance = schema.is_a?(Class) ? schema.new : schema
      json_schema = schema_instance.respond_to?(:to_json_schema) ? schema_instance.to_json_schema : schema_instance
      without_unsupported_limits(json_schema.deep_stringify_keys)
    end

    private

    def without_unsupported_limits(node)
      case node
      when Array then node.map { |item| without_unsupported_limits(item) }
      when Hash then schema_without_unsupported_limits(node)
      else node
      end
    end

    def schema_without_unsupported_limits(schema)
      limits = schema.select { |keyword, value| unsupported?(keyword, value) }
      supported = schema.except(*limits.keys).to_h { |keyword, value| [keyword, supported_value(keyword, value)] }
      return supported if limits.empty?

      note = "{#{limits.map { |keyword, value| "#{keyword}: #{value}" }.join(', ')}}"
      supported.merge('description' => [supported['description'], note].compact.join(' '))
    end

    def supported_value(keyword, value)
      return value.transform_values { |field| without_unsupported_limits(field) } if FIELD_MAPS.include?(keyword) && value.is_a?(Hash)

      without_unsupported_limits(value)
    end

    def unsupported?(keyword, value)
      UNSUPPORTED_KEYWORDS.include?(keyword) || (keyword == 'minItems' && value.to_i > 1)
    end
  end
end
