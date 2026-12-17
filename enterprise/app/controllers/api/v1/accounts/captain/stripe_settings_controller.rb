# What Captain may do with the account's Stripe connection: whether it can use Stripe at all, and the refund limits.
# The values are saved on the Stripe integration hook, and the hook validates them.
class Api::V1::Accounts::Captain::StripeSettingsController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :ensure_captain_stripe_available
  before_action :set_hook

  def show
    render json: Captain::Stripe::Settings.new(@hook)
  end

  def update
    @hook.with_lock do
      @hook.settings = @hook.settings.merge(Captain::Stripe::Settings::KEY => merged_settings)
      return render json: Captain::Stripe::Settings.new(@hook) if @hook.save
    end

    render_could_not_create_error(@hook.errors.full_messages.join(', '))
  end

  private

  def ensure_captain_stripe_available
    head :not_found unless Captain::Stripe::Settings.available?(Current.account)
  end

  def set_hook
    @hook = Current.account.hooks.find_by!(app_id: 'stripe', status: :enabled)
  end

  def merged_settings
    existing = (@hook.settings[Captain::Stripe::Settings::KEY] || {}).deep_dup
    updates = submitted_settings
    merged = existing.merge(updates)
    merged['refund_limits'] = nil if updates['enabled'] == false && !updates.key?('refund_limits')
    merged
  end

  # The values are passed on as they were sent, without a permit list. permit drops a value of the wrong shape, which
  # would save limits as off instead of failing. The hook checks every key and type.
  def submitted_settings
    Captain::Stripe::Settings::KEYS.each_with_object({}) do |key, settings|
      settings[key] = plain(params[key]) if params.key?(key)
    end
  end

  def plain(value)
    case value
    when ActionController::Parameters then value.to_unsafe_h.transform_values { |nested| plain(nested) }
    when Array then value.map { |item| plain(item) }
    else value
    end
  end
end
