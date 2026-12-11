# A tool installed from the tools catalog can declare guards that Chatwoot checks in code before every request:
# limits a person saves in the tool's settings, lookups that read current data from the provider, and rules that
# compare a value from those lookups with a limit. A guarded tool can also send an idempotency header.
#
# The model never sees the limits and cannot change the outcome. Every parameter of a guarded tool comes from a
# verified or stored value, so a guarded request only ever reaches a record of the verified customer.
module Concerns::ToolGuardable
  extend ActiveSupport::Concern

  NAME_PATTERN = '^[a-z][a-z0-9_]*$'.freeze
  CHECKS = %w[at_most under within_days].freeze
  ENDPOINT_ORIGIN_PATTERN = %r{\Ahttps://[^/?\#{}\s]+/}
  # Each lookup is a request to the provider before the tool's own request, and one with for_each runs once per stored value
  MAX_LOOKUPS = 3
  GUARDS_VALIDATION = {
    'type': 'object',
    'properties': {
      'idempotency_header': { 'type': 'string' },
      'settings': { 'type': 'array', 'items': { 'type': 'string', 'pattern': NAME_PATTERN }, 'uniqueItems': true },
      'lookups': {
        'type': 'object',
        'maxProperties': MAX_LOOKUPS,
        'propertyNames': { 'pattern': NAME_PATTERN },
        'additionalProperties': {
          'type': 'object',
          'properties': { 'url': { 'type': 'string' }, 'for_each': { 'type': 'string', 'pattern': NAME_PATTERN } },
          'required': ['url'], 'additionalProperties': false
        }
      },
      'rules': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': { 'check': { 'enum': CHECKS }, 'value': { 'type': 'string' },
                          'limit': { 'type': 'string' }, 'reason': { 'type': 'string', 'minLength': 1 } },
          'required': %w[check value limit reason], 'additionalProperties': false
        }
      }
    },
    'additionalProperties': false
  }.to_json.freeze

  included do
    validates_with JsonSchemaValidator, schema: GUARDS_VALIDATION, attribute_resolver: ->(record) { record.guards }
    validate :validate_guards
    validate :validate_settings
  end

  def guarded?
    guards.is_a?(Hash) && guards.present?
  end

  # A guarded request must reach a record of the verified customer only
  def requires_verified_customer?
    super || guarded?
  end

  # The names of the limits a person saves in settings. Until every one has a value, the tool refuses to run.
  def guard_settings
    guarded? ? Array(guards['settings']) : []
  end

  def render_lookup_url(template, context)
    render_template(template, context)
  end

  private

  def validate_guards
    return unless guarded?

    problem = guards_problem
    errors.add(:guards, I18n.t("captain.custom_tool.guards.#{problem}")) if problem
  end

  def guards_problem
    return :manifest_only if store_namespace.blank?
    return :unbound if takes_model_values?
    return :invalid unless valid_guard_definitions?

    :unknown_limit unless Array(guards['rules']).all? { |rule| guard_settings.include?(rule['limit']) }
  end

  def valid_guard_definitions?
    valid_guard_rules? && valid_guard_lookups? && valid_idempotency_header?
  end

  # Parsed, not run, since a function such as length() fails on the empty data a run would need
  def valid_guard_rules?
    Array(guards['rules']).all? { |rule| rule.is_a?(Hash) && JMESPath::Parser.new.parse(rule['value'].to_s) }
  rescue JMESPath::Errors::Error
    false
  end

  # Lookups carry the tool's credentials, so each one goes to the origin of the tool's own endpoint. The origin is read
  # from the fixed start of the endpoint, since the rest can be a template.
  def valid_guard_lookups?
    origin = endpoint_url.to_s[ENDPOINT_ORIGIN_PATTERN]
    guards.fetch('lookups', {}).values.all? do |lookup|
      origin.present? && lookup.is_a?(Hash) && lookup['url'].to_s.start_with?(origin) &&
        Liquid::Template.parse(lookup['url'], error_mode: :strict)
    end
  rescue Liquid::SyntaxError
    false
  end

  def valid_idempotency_header?
    name = guards['idempotency_header']
    name.nil? || (self.class::HEADER_NAME_PATTERN.match?(name.to_s) && !reserved_header?(name.to_s.downcase))
  end

  # Only known settings are accepted, so a typo can never switch a safety setting off. Switches are true or false,
  # and limits are whole numbers of 0 or more. A blank limit turns the guarded tool off.
  def validate_settings
    problem = settings_problem
    errors.add(:settings, I18n.t("captain.custom_tool.settings.#{problem.first}", **problem.last)) if problem
  end

  def settings_problem
    return [:invalid, {}] unless settings.is_a?(Hash)

    unknown = settings.keys - self.class::SETTING_KEYS - guard_settings
    return [:unknown, { names: unknown.join(', ') }] if unknown.any?
    return [:not_boolean, {}] unless valid_switches?

    invalid_limit = guard_settings.find { |name| settings.key?(name) && !valid_limit?(settings[name]) }
    [:not_limit, { name: invalid_limit }] if invalid_limit
  end

  def valid_switches?
    settings.slice(*self.class::SETTING_KEYS).values.all? { |value| [true, false].include?(value) }
  end

  def valid_limit?(value)
    value.nil? || (value.is_a?(Integer) && value >= 0)
  end
end
