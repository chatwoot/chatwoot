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
    updates = submitted_settings
    return render_could_not_create_error('Captain Stripe settings must be an object') unless updates.is_a?(Hash)

    @hook.with_lock do
      @hook.settings = @hook.settings.merge(Captain::Stripe::Settings::KEY => merged_settings(updates))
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

  def merged_settings(updates)
    existing = (@hook.settings[Captain::Stripe::Settings::KEY] || {}).deep_dup
    merged = existing.merge(updates)
    merged['refund_limits'] = nil if updates['enabled'] == false && !updates.key?('refund_limits')
    merged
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
