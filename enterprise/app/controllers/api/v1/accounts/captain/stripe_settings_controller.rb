# What Captain may do with the account's Stripe connection: whether it can use Stripe at all, and the refund limits.
# The values are saved on the Stripe integration hook, and the hook validates them.
class Api::V1::Accounts::Captain::StripeSettingsController < Api::V1::Accounts::BaseController
  CONNECTION_CONTROL_KEYS = %w[expected_revision expected_hook_id expected_stripe_account_id expected_mode].freeze
  CONTROL_KEYS = (%w[tool refund_limits_action] + CONNECTION_CONTROL_KEYS).freeze
  REQUEST_KEYS = (Captain::Stripe::Settings::KEYS - [Captain::Stripe::Settings::ASSISTANTS_KEY] + CONTROL_KEYS).freeze
  ASSISTANT_REQUEST_KEYS = (Captain::Stripe::Settings::ASSISTANT_KEYS + CONNECTION_CONTROL_KEYS).freeze
  REFUND_LIMIT_ACTIONS = %w[edit enable].freeze
  CONNECTION_MODES = %w[live sandbox].freeze

  before_action :check_admin_authorization?
  before_action :ensure_captain_stripe_available
  before_action :set_hook

  rescue_from JSON::ParserError, with: :render_invalid_json

  def show
    render json: settings_json
  end

  def update
    updates = submitted_settings
    validation_error = validate_request_payload(updates)
    return render_could_not_create_error(validation_error) if validation_error

    save_locked_settings { |current| conflict_message(updates, current) || merged_settings(updates, current) }
  end

  def update_assistant
    assistant = Current.account.captain_assistants.find(params[:assistant_id])
    updates = submitted_settings
    validation_error = validate_assistant_payload(updates)
    return render_could_not_create_error(validation_error) if validation_error

    save_locked_settings(assistant_id: assistant.id) do |current|
      assistant_conflict_message(updates, current) || merged_assistant_settings(assistant, updates)
    end
  end

  private

  def ensure_captain_stripe_available
    head :not_found unless Captain::Stripe::Settings.available?(Current.account)
  end

  def set_hook
    @hook = Current.account.hooks.find_by!(app_id: 'stripe', status: :enabled)
  end

  def render_invalid_json
    render_could_not_create_error('Captain Stripe settings must be valid JSON')
  end

  # The lock reloads the hook, so the block reads fresh defaults and assistant entries and concurrent saves survive.
  def save_locked_settings(assistant_id: nil)
    @hook.with_lock do
      current = Captain::Stripe::Settings.new(@hook, assistant_id: assistant_id)
      result = yield(current)
      return render json: { error: result, settings: settings_json }, status: :conflict if result.is_a?(String)

      @hook.settings = @hook.settings.merge(Captain::Stripe::Settings::KEY => result)
      return render json: settings_json if @hook.save
    end

    render_could_not_create_error(@hook.errors.full_messages.join(', '))
  end

  def validate_request_payload(updates)
    return 'Captain Stripe settings must be an object' unless updates.is_a?(Hash)

    unknown_keys = updates.keys - REQUEST_KEYS
    return "Captain Stripe settings has unknown keys: #{unknown_keys.join(', ')}" if unknown_keys.any?

    validate_expected_connection(updates) || validate_refund_and_tool_controls(updates)
  end

  def validate_assistant_payload(updates)
    return 'Captain Stripe settings must be an object' unless updates.is_a?(Hash)

    unknown_keys = updates.keys - ASSISTANT_REQUEST_KEYS
    return "Captain Stripe settings has unknown keys: #{unknown_keys.join(', ')}" if unknown_keys.any?

    if updates['access'] == Captain::Stripe::Settings::DEFAULT_ACCESS && !updates['refund_limits'].nil?
      return 'refund_limits is allowed only with custom access'
    end

    validate_expected_connection(updates)
  end

  def validate_expected_connection(updates)
    return 'expected_revision must be a string' if updates.key?('expected_revision') && !updates['expected_revision'].is_a?(String)
    return 'expected_hook_id must be an integer' if updates.key?('expected_hook_id') && !updates['expected_hook_id'].is_a?(Integer)
    return 'expected_stripe_account_id must be a string' if invalid_stripe_account_id?(updates)
    return 'expected_mode must be live or sandbox' if invalid_mode?(updates)

    nil
  end

  def validate_refund_and_tool_controls(updates)
    return 'refund_limits_action must be edit or enable' if invalid_refund_action?(updates)
    return 'tool cannot be combined with disabled_tools' if updates.key?('tool') && updates.key?('disabled_tools')

    validate_tool_delta(updates['tool']) if updates.key?('tool')
  end

  def invalid_stripe_account_id?(updates)
    updates.key?('expected_stripe_account_id') && !updates['expected_stripe_account_id'].is_a?(String)
  end

  def invalid_mode?(updates)
    updates.key?('expected_mode') && CONNECTION_MODES.exclude?(updates['expected_mode'])
  end

  def invalid_refund_action?(updates)
    updates.key?('refund_limits_action') && REFUND_LIMIT_ACTIONS.exclude?(updates['refund_limits_action'])
  end

  def validate_tool_delta(tool)
    return 'tool must be an object with id and enabled' unless tool.is_a?(Hash) && tool.keys.sort == %w[enabled id]
    return 'tool.id must be a known Stripe read tool' unless Captain::Stripe::Settings::READ_TOOL_IDS.include?(tool['id'])
    return 'tool.enabled must be true or false' unless [true, false].include?(tool['enabled'])

    nil
  end

  def conflict_message(updates, current)
    message = assistant_conflict_message(updates, current)
    return message if message

    if updates['refund_limits_action'] == 'edit' && current.refund_limits.nil?
      return 'Refunds were disabled in another session. Enable refunds again to set limits.'
    end

    nil
  end

  def assistant_conflict_message(updates, current)
    return connection_conflict_message if connection_mismatch?(updates, current)

    if updates.key?('expected_revision') && updates['expected_revision'] != current.policy_revision
      return 'Captain Stripe settings changed in another session. Review the latest settings and try again.'
    end

    nil
  end

  def connection_mismatch?(updates, current)
    (updates.key?('expected_hook_id') && updates['expected_hook_id'] != current.hook.id) ||
      (updates.key?('expected_stripe_account_id') && updates['expected_stripe_account_id'] != current.hook.reference_id) ||
      (updates.key?('expected_mode') && updates['expected_mode'] != current.mode)
  end

  def connection_conflict_message
    'Stripe connection changed in another session. Review the connected Stripe account and try again.'
  end

  def merged_settings(updates, current)
    entries = assistant_entries
    field_updates = updates.except(*CONTROL_KEYS)
    field_updates['disabled_tools'] = apply_tool_delta(current.disabled_tools, updates['tool']) if updates.key?('tool')
    merged = defaults.merge(field_updates)
    merged['refund_limits'] = nil if field_updates['enabled'] == false && !field_updates.key?('refund_limits')
    attach_assistant_entries(merged, entries)
  end

  def merged_assistant_settings(assistant, updates)
    entries = assistant_entries.merge(assistant.id.to_s => submitted_assistant_entry(updates)).compact
    attach_assistant_entries(defaults, entries)
  end

  def attach_assistant_entries(captain_settings, entries)
    entries.any? ? captain_settings.merge(Captain::Stripe::Settings::ASSISTANTS_KEY => entries) : captain_settings
  end

  def defaults
    (@hook.settings[Captain::Stripe::Settings::KEY] || {}).except(Captain::Stripe::Settings::ASSISTANTS_KEY).deep_dup
  end

  # Entries of assistants that still exist. An entry of a deleted assistant is dropped on the next save.
  def assistant_entries
    Captain::Stripe::Settings.new(@hook).assistant_entries.slice(*assistants.map { |assistant| assistant.id.to_s })
  end

  def assistants
    @assistants ||= Current.account.captain_assistants.includes(:inboxes).order(:name).to_a
  end

  # nil removes the entry, so the assistant follows the account defaults again
  def submitted_assistant_entry(updates)
    return if updates['access'] == Captain::Stripe::Settings::DEFAULT_ACCESS

    updates.slice(*Captain::Stripe::Settings::ASSISTANT_KEYS).compact
  end

  def settings_json
    entries = assistant_entries
    Captain::Stripe::Settings.new(@hook).as_json.merge(assistants: assistants.map { |assistant| assistant_json(assistant, entries) })
  end

  def assistant_json(assistant, entries)
    entry = entries[assistant.id.to_s] || {}
    { id: assistant.id, name: assistant.name, inboxes: assistant.inboxes.map { |inbox| { id: inbox.id, name: inbox.name } },
      access: entry['access'] || Captain::Stripe::Settings::DEFAULT_ACCESS, refund_limits: entry['refund_limits'],
      policy_revision: Captain::Stripe::Settings.new(@hook, assistant_id: assistant.id).policy_revision }
  end

  def apply_tool_delta(current_disabled, tool)
    tool['enabled'] ? current_disabled - [tool['id']] : (current_disabled + [tool['id']]).uniq
  end

  def submitted_settings
    return JSON.parse(request.raw_post) if request.media_type == 'application/json' && request.raw_post.present?

    plain(request.request_parameters)
  end

  def plain(value)
    case value
    when ActionController::Parameters then value.to_unsafe_h.transform_values { |nested| plain(nested) }
    when Hash then value.transform_values { |nested| plain(nested) }
    when Array then value.map { |item| plain(item) }
    else value
    end
  end
end
