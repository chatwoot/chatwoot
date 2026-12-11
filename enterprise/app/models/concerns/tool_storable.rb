# A tool installed from the tools catalog can keep values from its response for the rest of the conversation, and a
# later tool of the same toolset can take them, as a parameter with the source stored.<name>.
#
# Chatwoot writes the values, never the model. A tool that stores values may not take any value the model fills, so
# every stored value traces back to the email the customer verified.
module Concerns::ToolStorable
  extend ActiveSupport::Concern

  STORED_SOURCE_PREFIX = 'stored.'.freeze
  STORE_NAME_PATTERN = /\A[a-z][a-z0-9_]*\z/

  included do
    validate :validate_stored_values
  end

  # A stored value exists only for a verified customer, so a tool that takes one needs a verified customer too
  def requires_verified_customer?
    super || stored_params.any?
  end

  def stored_params
    param_schema.select { |param_def| param_def['source'].to_s.start_with?(STORED_SOURCE_PREFIX) }
  end

  def stored_name(param_def)
    param_def['source'].delete_prefix(STORED_SOURCE_PREFIX)
  end

  # Stored values are kept per toolset installation, so two toolsets never read each other's values
  def store_namespace
    source_metadata&.dig('installation_id')
  end

  # The enabled tools of the same toolset installation that store this name, by the name the model calls them
  def store_writers(name)
    assistant.custom_tools.enabled.installed
             .select { |tool| tool.store_namespace == store_namespace && tool.stores.key?(name) }
             .map(&:slug)
  end

  # Checked again when a response comes back, so a row changed outside validation still cannot store model input
  def stores_values?
    stores.present? && store_namespace.present? && !takes_model_values?
  end

  private

  def validate_stored_values
    return if stores.blank? && stored_params.empty?

    problem = stored_values_problem
    errors.add(:stores, I18n.t("captain.custom_tool.stores.#{problem}")) if problem
  end

  def stored_values_problem
    return :manifest_only if store_namespace.blank?
    return :invalid unless valid_stores? && valid_stored_params?

    :unbound if stores.present? && takes_model_values?
  end

  def takes_model_values?
    param_schema.any? { |param_def| param_def['source'].blank? }
  end

  # Each name maps to a JMESPath expression that picks the values from the response
  def valid_stores?
    stores.is_a?(Hash) && stores.all? do |name, expression|
      STORE_NAME_PATTERN.match?(name) && expression.is_a?(String) && JMESPath.search(expression, {}).then { true }
    end
  rescue JMESPath::Errors::Error
    false
  end

  def valid_stored_params?
    stored_params.all? { |param_def| STORE_NAME_PATTERN.match?(stored_name(param_def)) }
  end
end
