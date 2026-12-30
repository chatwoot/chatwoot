class WooCommerce::AccountOrderLookup
  def initialize(account:, contact:)
    @account = account
    @contact = contact
  end

  def perform
    enabled_hooks.map { |hook| store_result(hook) }
  end

  private

  attr_reader :account, :contact

  def enabled_hooks
    account.hooks.where(app_id: 'woocommerce', status: :enabled).order(:id)
  end

  def store_result(hook)
    {
      id: hook.id,
      name: hook.settings['name'],
      store_url: hook.settings['store_url'],
      error: nil,
      orders: WooCommerce::OrderLookup.new(hook: hook, contact: contact).perform
    }
  rescue WooCommerce::Client::Error => e
    {
      id: hook.id,
      name: hook.settings['name'],
      store_url: hook.settings['store_url'],
      error: e.message,
      orders: []
    }
  end
end
