# What Captain may do with the account's Stripe connection: whether it can use Stripe at all, and the refund limits.
# The values are saved on the Stripe integration hook, and the hook validates them.
class Api::V1::Accounts::Captain::StripeSettingsController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :ensure_captain_stripe_available
  before_action :set_hook

  def show
    render json: settings_json
  end

  def update
    submitted = submitted_settings
    save_settings { |_defaults, entries| [submitted, entries] }
  end

  def update_assistant
    assistant = Current.account.captain_assistants.find(params[:assistant_id])
    entry = submitted_assistant_entry
    save_settings { |defaults, entries| [defaults, entries.merge(assistant.id.to_s => entry).compact] }
  end

  private

  def ensure_captain_stripe_available
    head :not_found unless Captain::Stripe::Settings.available?(Current.account)
  end

  def set_hook
    @hook = Current.account.hooks.find_by!(app_id: 'stripe', status: :enabled)
  end

  # The lock reloads the hook, so the block gets the saved defaults and entries and two saves cannot erase each other
  def save_settings
    saved = @hook.with_lock do
      captain_settings, entries = yield(defaults, assistant_entries)
      captain_settings = captain_settings.merge(Captain::Stripe::Settings::ASSISTANTS_KEY => entries) if entries.any?
      @hook.settings = @hook.settings.merge(Captain::Stripe::Settings::KEY => captain_settings)
      @hook.save
    end
    return render json: settings_json if saved

    render_could_not_create_error(@hook.errors.full_messages.join(', '))
  end

  def defaults
    (@hook.settings[Captain::Stripe::Settings::KEY] || {}).except(Captain::Stripe::Settings::ASSISTANTS_KEY)
  end

  # Entries of assistants that still exist. An entry of a deleted assistant is dropped on the next save.
  def assistant_entries
    Captain::Stripe::Settings.new(@hook).assistant_entries.slice(*assistants.map { |assistant| assistant.id.to_s })
  end

  def assistants
    @assistants ||= Current.account.captain_assistants.includes(:inboxes).order(:name).to_a
  end

  # nil removes the entry, so the assistant follows the account defaults again
  def submitted_assistant_entry
    access = plain(params[:access])
    return if access == Captain::Stripe::Settings::DEFAULT_ACCESS

    { 'access' => access, 'refund_limits' => plain(params[:refund_limits]) }.compact
  end

  def settings_json
    entries = assistant_entries
    Captain::Stripe::Settings.new(@hook).as_json.merge(assistants: assistants.map { |assistant| assistant_json(assistant, entries) })
  end

  def assistant_json(assistant, entries)
    entry = entries[assistant.id.to_s] || {}
    { id: assistant.id, name: assistant.name, inboxes: assistant.inboxes.map { |inbox| { id: inbox.id, name: inbox.name } },
      access: entry['access'] || Captain::Stripe::Settings::DEFAULT_ACCESS, refund_limits: entry['refund_limits'] }
  end

  # The values are passed on as they were sent, without a permit list. permit drops a value of the wrong shape, which
  # would save limits as off instead of failing. The hook checks every key and type.
  def submitted_settings
    settings = { 'enabled' => plain(params[:enabled]), 'refund_limits' => plain(params[:refund_limits]) }
    settings['disabled_tools'] = plain(params[:disabled_tools]) if params.key?(:disabled_tools)
    settings
  end

  def plain(value)
    case value
    when ActionController::Parameters then value.to_unsafe_h.transform_values { |nested| plain(nested) }
    when Array then value.map { |item| plain(item) }
    else value
    end
  end
end
