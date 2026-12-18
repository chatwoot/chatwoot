# What an admin allows Captain to do with the account's Stripe connection. It is saved on the Stripe integration hook
# under settings['captain'], next to the connection it applies to:
#
#   { 'enabled' => true,
#     'disabled_tools' => ['stripe_invoice_list'],
#     'refund_limits' => { 'max_amounts' => { 'usd' => 5000 }, 'max_payment_age_days' => 30,
#                          'max_refunds' => 2, 'refund_period_days' => 30 } }
#
# Amounts are in the currency's smallest unit, as Stripe sends them, so one limit is never applied to another currency.
# Read tools are enabled by default once Captain is turned on, and an admin can disable individual ones.
# Captain makes no refund until refund_limits is saved.
#
# These values are the account defaults. An assistant follows them unless it has an entry under 'assistants', keyed
# by its ID:
#
#   'assistants' => { '12' => { 'access' => 'custom', 'refund_limits' => { ... } },
#                     '13' => { 'access' => 'billing_only' },
#                     '14' => { 'access' => 'none' } }
#
# An entry only narrows or replaces the refund part. With the defaults off, no assistant uses Stripe.
class Captain::Stripe::Settings
  FEATURE_FLAG = 'captain_stripe'.freeze
  KEY = 'captain'.freeze
  KEYS = %w[enabled disabled_tools refund_limits assistants].freeze
  ASSISTANTS_KEY = 'assistants'.freeze
  ASSISTANT_ID = /\A[1-9]\d{0,18}\z/
  ASSISTANT_KEYS = %w[access refund_limits].freeze
  DEFAULT_ACCESS = 'default'.freeze
  CUSTOM_ACCESS = 'custom'.freeze
  BILLING_ONLY_ACCESS = 'billing_only'.freeze
  NO_ACCESS = 'none'.freeze
  ACCESS_CHOICES = [CUSTOM_ACCESS, BILLING_ONLY_ACCESS, NO_ACCESS].freeze
  READ_TOOL_IDS = %w[stripe_find_customer stripe_payment_list stripe_invoice_list stripe_subscription_list].freeze
  REFUND_TOOL_ID = 'stripe_refund_payment'.freeze
  LIMIT_KEYS = %w[max_amounts max_payment_age_days max_refunds refund_period_days].freeze
  CURRENCY = /\A[a-z]{3}\z/
  MAX_CURRENCIES = 30
  # Stripe accepts amounts of up to eight digits
  AMOUNT_RANGE = (1..99_999_999)
  DAYS_RANGE = (1..365)
  REFUNDS_RANGE = (1..100)

  def self.available?(account)
    account.feature_enabled?(FEATURE_FLAG) && Integrations::App.find(id: 'stripe').active?(account)
  end

  # What one assistant may do. Every Captain caller goes through here, so no caller reads the account defaults alone.
  def self.for(assistant)
    account = assistant.account
    return unless available?(account)

    hook = account.hooks.find_by(app_id: 'stripe', status: :enabled)
    new(hook, assistant_id: assistant.id) if hook && Integrations::Stripe::Connection.new(hook).usable?
  end

  # Errors for a value an admin sent. Every value is checked for its exact type, so a string or a nested value is
  # refused instead of being saved as something else.
  def self.errors_for(value)
    return [] if value.nil?
    return ['must be an object'] unless value.is_a?(Hash)
    return ["has unknown keys: #{(value.keys - KEYS).join(', ')}"] if (value.keys - KEYS).any?

    errors = []
    errors << 'enabled must be true or false' unless [true, false, nil].include?(value['enabled'])
    errors << 'refund_limits requires enabled to be true' if value['refund_limits'].present? && value['enabled'] != true
    errors.concat(disabled_tool_errors(value['disabled_tools']))
    errors.concat(limit_errors(value['refund_limits']))
    errors.concat(assistant_errors(value[ASSISTANTS_KEY]))
  end

  def self.assistant_errors(assistants)
    return [] if assistants.nil?
    return ['assistants must be an object'] unless assistants.is_a?(Hash)
    return ['assistants keys must be assistant IDs'] unless assistants.keys.all? { |id| ASSISTANT_ID.match?(id) }

    assistants.flat_map { |id, entry| assistant_entry_errors(entry).map { |message| "assistants.#{id} #{message}" } }
  end
  private_class_method :assistant_errors

  def self.assistant_entry_errors(entry)
    return ['must be an object'] unless entry.is_a?(Hash)
    return ["has unknown keys: #{(entry.keys - ASSISTANT_KEYS).join(', ')}"] if (entry.keys - ASSISTANT_KEYS).any?
    return ["access must be one of: #{ACCESS_CHOICES.join(', ')}"] unless ACCESS_CHOICES.include?(entry['access'])
    return entry.key?('refund_limits') ? ['refund_limits is allowed only with custom access'] : [] unless entry['access'] == CUSTOM_ACCESS
    return ['refund_limits is required with custom access'] if entry['refund_limits'].nil?

    limit_errors(entry['refund_limits'])
  end
  private_class_method :assistant_entry_errors

  def self.disabled_tool_errors(tools)
    return [] if tools.nil?
    return ['disabled_tools must be a list of Stripe tool IDs'] unless tools.is_a?(Array) && tools.all?(String)

    unknown = tools - READ_TOOL_IDS
    return ["disabled_tools has unknown tools: #{unknown.join(', ')}"] if unknown.any?

    []
  end
  private_class_method :disabled_tool_errors

  def self.limit_errors(limits)
    return [] if limits.nil?
    return ['refund_limits must be an object'] unless limits.is_a?(Hash)
    return ["refund_limits must have exactly these keys: #{LIMIT_KEYS.join(', ')}"] unless limits.keys.sort == LIMIT_KEYS

    errors = amount_errors(limits['max_amounts'])
    errors << 'max_payment_age_days must be a whole number from 1 to 365' unless whole_number_in?(limits['max_payment_age_days'], DAYS_RANGE)
    errors << 'max_refunds must be a whole number from 1 to 100' unless whole_number_in?(limits['max_refunds'], REFUNDS_RANGE)
    errors << 'refund_period_days must be a whole number from 1 to 365' unless whole_number_in?(limits['refund_period_days'], DAYS_RANGE)
    errors
  end
  private_class_method :limit_errors

  def self.amount_errors(amounts)
    return ['max_amounts must be an object with at least one currency'] unless amounts.is_a?(Hash) && amounts.any?
    return ["max_amounts can hold at most #{MAX_CURRENCIES} currencies"] if amounts.size > MAX_CURRENCIES

    amount_entry_errors(amounts)
  end
  private_class_method :amount_errors

  def self.amount_entry_errors(amounts)
    return ['max_amounts keys must be three-letter lowercase currency codes'] unless amounts.keys.all? { |code| CURRENCY.match?(code) }
    return [] if amounts.values.all? { |amount| whole_number_in?(amount, AMOUNT_RANGE) }

    ['max_amounts values must be whole numbers from 1 to 99999999, in the smallest unit of the currency']
  end
  private_class_method :amount_entry_errors

  def self.whole_number_in?(value, range)
    value.is_a?(Integer) && range.cover?(value)
  end
  private_class_method :whole_number_in?

  attr_reader :hook

  # Without an assistant, this reads the account defaults
  def initialize(hook, assistant_id: nil)
    @hook = hook
    @assistant_id = assistant_id
  end

  def enabled?
    stored['enabled'] == true && access != NO_ACCESS
  end

  def access
    assistant_entry['access'] || DEFAULT_ACCESS
  end

  def assistant_entries
    entries = stored[ASSISTANTS_KEY]
    entries.is_a?(Hash) ? entries : {}
  end

  def disabled_tools
    Array(stored['disabled_tools']).uniq
  end

  def tool_enabled?(tool_id)
    return false unless enabled?
    return refund_limits.present? if tool_id == REFUND_TOOL_ID

    READ_TOOL_IDS.include?(tool_id) && disabled_tools.exclude?(tool_id)
  end

  def any_tool_enabled?
    enabled? && ((READ_TOOL_IDS - disabled_tools).any? || refund_limits.present?)
  end

  # nil until an admin saves the limits, which keeps refunds off
  def refund_limits
    case access
    when CUSTOM_ACCESS then assistant_entry['refund_limits']
    when DEFAULT_ACCESS then stored['refund_limits']
    end
  end

  def mode
    @hook.settings.fetch('livemode', false) ? 'live' : 'sandbox'
  end

  def policy_revision
    Digest::SHA256.hexdigest(
      [@hook.id, @hook.reference_id, @hook.settings['livemode'], enabled?, disabled_tools.sort, access, refund_limits].to_json
    ).first(16)
  end

  def as_json(*)
    {
      enabled: enabled?,
      disabled_tools: disabled_tools,
      refund_limits: refund_limits,
      policy_revision: policy_revision,
      hook_id: @hook.id,
      stripe_account_id: @hook.reference_id,
      mode: mode
    }
  end

  private

  def stored
    @hook.settings[KEY] || {}
  end

  def assistant_entry
    entry = @assistant_id && assistant_entries[@assistant_id.to_s]
    entry.is_a?(Hash) ? entry : {}
  end
end
