class Api::V1::Accounts::Integrations::BaseController < Api::V1::Accounts::BaseController
  private

  def destroy_integration_hook!(widget: nil)
    return @hook.destroy! unless @hook.shopify?

    widget ||= shopify_widget_for_disconnect
    @hook.with_lock do
      widget.clear! if @hook.settings&.fetch('custom_app_id', nil).blank?
      @hook.destroy!
    end
  end

  def shopify_widget_for_disconnect
    widget = Shopify::StorefrontWidget.new(hook: @hook, refresh: false)
    widget.refresh_access_token! if @hook.settings&.fetch('custom_app_id', nil).blank?
    widget
  end

  # Managing an integration hook (create/update/destroy) is admin-only, enforced via HookPolicy.
  # Subclasses opt in per action with `before_action :check_authorization, only: [...]`.
  def check_authorization
    authorize(:hook)
  end
end

Api::V1::Accounts::Integrations::BaseController.prepend_mod_with('Api::V1::Accounts::Integrations::BaseController')
