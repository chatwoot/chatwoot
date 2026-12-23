# What Captain may do with the account's Stripe connection: whether it can use Stripe at all, and the refund limits.
# The values are saved on the Stripe integration hook, and the hook validates them.
class Api::V1::Accounts::Captain::StripeSettingsController < Api::V1::Accounts::BaseController
  CONTROL_KEYS = %w[tool refund_limits_action expected_revision expected_hook_id expected_stripe_account_id expected_mode].freeze
  REQUEST_KEYS = (Captain::Stripe::Settings::KEYS + CONTROL_KEYS).freeze
  REFUND_LIMIT_ACTIONS = %w[edit enable].freeze
  CONNECTION_MODES = %w[live sandbox].freeze

  before_action :check_admin_authorization?
  before_action :ensure_captain_stripe_available
  before_action :set_hook

  def show
    render json: Captain::Stripe::Settings.new(@hook)
  end

  def update
    updates = submitted_settings
    validation_error = validate_request_payload(updates)
    return render_could_not_create_error(validation_error) if validation_error

    @hook.with_lock do
      current = Captain::Stripe::Settings.new(@hook)
      conflict = conflict_message(updates, current)
      return render json: { error: conflict, settings: current }, status: :conflict if conflict

      @hook.settings = @hook.settings.merge(Captain::Stripe::Settings::KEY => merged_settings(updates, current))
      return render json: Captain::Stripe::Settings.new(@hook) if @hook.save
    end

    render_could_not_create_error(@hook.errors.full_messages.join(', '))
  rescue JSON::ParserError
    render_could_not_create_error('Captain Stripe settings must be valid JSON')
  end

  private

  def ensure_captain_stripe_available
    head :not_found unless Captain::Stripe::Settings.available?(Current.account)
  end

  def set_hook
    @hook = Current.account.hooks.find_by!(app_id: 'stripe', status: :enabled)
  end

  def validate_request_payload(updates)
    return 'Captain Stripe settings must be an object' unless updates.is_a?(Hash)

    unknown_keys = updates.keys - REQUEST_KEYS
    return "Captain Stripe settings has unknown keys: #{unknown_keys.join(', ')}" if unknown_keys.any?

    validate_control_fields(updates)
  end

  def validate_control_fields(updates)
    validate_expected_connection(updates) ||
      validate_refund_and_tool_controls(updates)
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
    return connection_conflict_message if connection_mismatch?(updates, current)

    if updates.key?('expected_revision') && updates['expected_revision'] != current.policy_revision
      return 'Captain Stripe settings changed in another session. Review the latest settings and try again.'
    end

    if updates['refund_limits_action'] == 'edit' && current.refund_limits.nil?
      return 'Refunds were disabled in another session. Enable refunds again to set limits.'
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
    existing = (@hook.settings[Captain::Stripe::Settings::KEY] || {}).deep_dup
    field_updates = updates.except(*CONTROL_KEYS)
    field_updates['disabled_tools'] = apply_tool_delta(current.disabled_tools, updates['tool']) if updates.key?('tool')
    merged = existing.merge(field_updates)
    merged['refund_limits'] = nil if field_updates['enabled'] == false && !field_updates.key?('refund_limits')
    merged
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
