class AutomationRules::ConditionValidationService
  ATTRIBUTE_MODEL = 'conversation_attribute'.freeze

  def initialize(rule)
    @rule = rule
    @account = rule.account

    file = File.read('./lib/filters/filter_keys.yml')
    @filters = YAML.safe_load(file)

    @conversation_filters = @filters['conversations']
    @contact_filters = @filters['contacts']
    @message_filters = @filters['messages']
  end

  def perform
    @rule.conditions.each do |condition|
      return false unless valid_condition_key_types?(condition) && valid_condition?(condition) && valid_query_operator?(condition)
    end

    true
  end

  private

  def valid_condition_key_types?(condition)
    return false unless condition.is_a?(Hash)

    required_keys_valid = Filters::ConditionValidator::REQUIRED_STRING_CONDITION_KEYS.all? do |key|
      condition[key].is_a?(String)
    end
    optional_keys_valid = Filters::ConditionValidator::OPTIONAL_STRING_CONDITION_KEYS.all? do |key|
      condition[key].nil? || condition[key].is_a?(String)
    end

    required_keys_valid && optional_keys_valid
  end

  def valid_query_operator?(condition)
    query_operator = condition['query_operator']

    return true if query_operator.nil?
    return false unless query_operator.is_a?(String)
    return true if query_operator.empty?

    %w[AND OR].include?(query_operator.upcase)
  end

  def valid_condition?(condition)
    key = condition['attribute_key']
    if key == Captain::AutomationConditionService::ATTRIBUTE_KEY
      return Captain::AutomationConditionService::OPERATORS.include?(condition['filter_operator'])
    end

    conversation_filter = @conversation_filters[key]
    contact_filter = @contact_filters[key]
    message_filter = @message_filters[key]

    if conversation_filter || contact_filter || message_filter
      operation_valid?(condition, conversation_filter || contact_filter || message_filter)
    else
      custom_attribute_present?(key, condition['custom_attribute_type'])
    end
  end

  def operation_valid?(condition, filter)
    filter_operator = condition['filter_operator']

    # attribute changed is a special case
    return true if filter_operator == 'attribute_changed'

    filter['filter_operators'].include?(filter_operator)
  end

  def custom_attribute_present?(attribute_key, attribute_model)
    attribute_model = attribute_model.presence || self.class::ATTRIBUTE_MODEL

    @account.custom_attribute_definitions.where(
      attribute_model: attribute_model
    ).find_by(attribute_key: attribute_key).present?
  end
end
