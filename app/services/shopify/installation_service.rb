class Shopify::InstallationService
  def initialize(account:, pending_installation:)
    @account = account
    @pending_installation = pending_installation
  end

  def perform
    raise Shopify::PendingInstallation::Error, 'This account uses a custom Shopify app' if @account.shopify_custom_app&.enabled?

    hook = @pending_installation.with_current_installation { install_hook }
    @pending_installation.consume!
  rescue Shopify::PendingInstallation::CommitOutcomeUnknown
    raise
  rescue ActiveRecord::RecordNotUnique
    raise_duplicate_shop!
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.is_a?(Integrations::Hook) && e.record.errors.added?(:reference_id, :taken)

    raise_duplicate_shop!
  rescue StandardError
    hook&.destroy!
    raise
  end

  private

  def install_hook
    data = @pending_installation.data
    raise_duplicate_shop! if shopify_shop_exists?(data['shop'])

    create_shopify_hook(data)
  end

  def create_shopify_hook(data)
    @account.with_lock do
      unless @account.internal_attributes['billing_provider'] == 'shopify'
        raise Shopify::PendingInstallation::IneligibleAccount, 'Stripe accounts must connect Shopify from the dashboard'
      end

      if @account.hooks.exists?(app_id: 'shopify')
        raise Shopify::PendingInstallation::AccountAlreadyConnected, 'This account already has a Shopify connection'
      end

      @account.hooks.create!(
        Shopify::OfflineToken.installation_attributes(data, shop: data['shop'], connected_at: data.fetch('connected_at'))
      )
    end
  end

  def shopify_shop_exists?(shop)
    Integrations::Hook.where(app_id: 'shopify').exists?(['LOWER(reference_id) = ?', shop.downcase])
  end

  def raise_duplicate_shop!
    raise Shopify::PendingInstallation::DuplicateShop, 'This Shopify store is already connected'
  end
end
