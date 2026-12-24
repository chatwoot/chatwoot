module Filters::ConditionValidator
  REQUIRED_STRING_CONDITION_KEYS = %w[attribute_key filter_operator].freeze
  OPTIONAL_STRING_CONDITION_KEYS = %w[custom_attribute_type].freeze
  STRING_VALUE_ATTRIBUTES = %w[status priority].freeze

  def validate_query_operator
    @params[:payload].each_with_index do |query_hash, index|
      validate_single_condition(query_hash)
      validate_string_values(query_hash)
      next unless index == @params[:payload].length - 1

      raise CustomExceptions::CustomFilter::InvalidQueryOperator.new({}) if query_hash['query_operator'].present?
    end
  end

  def validate_single_condition(condition)
    validate_condition_key_types(condition)
    values = Array.wrap(condition['values'])
    raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: condition['attribute_key']) if values.any? { |v| v.respond_to?(:to_h) }

    return if condition['query_operator'].to_s.empty?

    raise CustomExceptions::CustomFilter::InvalidQueryOperator.new({}) unless %w[AND OR].include?(condition['query_operator'].to_s.upcase)
  end

  # Condition keys must be plain strings (with custom_attribute_type optional).
  # query_operator is validated separately by the AND/OR allowlist above.
  def validate_condition_key_types(condition)
    REQUIRED_STRING_CONDITION_KEYS.each do |key|
      raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: key) unless condition[key].is_a?(String)
    end

    OPTIONAL_STRING_CONDITION_KEYS.each do |key|
      value = condition[key]
      raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: key) unless value.nil? || value.is_a?(String)
    end
  end

  def validate_string_values(query_hash)
    return unless STRING_VALUE_ATTRIBUTES.include?(query_hash['attribute_key'])
    return unless @filters[filter_config[:entity].downcase.pluralize].key?(query_hash['attribute_key'])
    return if query_hash['values'].is_a?(Array) && query_hash['values'].all?(String)

    raise CustomExceptions::CustomFilter::InvalidValue.new(attribute_name: query_hash['attribute_key'])
  end
end
