class Api::V1::Accounts::Integrations::WooCommerceController < Api::V1::Accounts::Integrations::BaseController
  before_action :ensure_woocommerce_enabled
  before_action :check_authorization, except: [:orders]
  before_action :fetch_store, only: [:update_store, :destroy_store]

  def stores
    render json: { stores: woocommerce_hooks.map { |hook| store_payload(hook) } }
  end

  def create_store
    hook = Current.account.hooks.new(store_hook_attributes)
    persist_verified_store!(hook)
  end

  def update_store
    @hook.assign_attributes(store_hook_attributes(existing: @hook))
    persist_verified_store!(@hook)
  end

  def destroy_store
    @hook.destroy!
    head :ok
  end

  def orders
    contact = Current.account.contacts.find_by(id: params[:contact_id])
    if contact.blank? || (contact.email.blank? && contact.phone_number.blank?)
      return render json: { error: 'Contact information missing' }, status: :unprocessable_entity
    end

    authorize(contact, :show?)
    render json: { stores: WooCommerce::AccountOrderLookup.new(account: Current.account, contact: contact).perform }
  end

  private

  def ensure_woocommerce_enabled
    head :not_found unless WooCommerce::FeatureGate.enabled?(account: Current.account)
  end

  def woocommerce_hooks
    Current.account.hooks.where(app_id: 'woocommerce').order(:id)
  end

  def fetch_store
    @hook = woocommerce_hooks.find(params[:id])
  end

  def store_params
    params.require(:store).permit(:name, :store_url, :consumer_key, :consumer_secret)
  end

  def store_hook_attributes(existing: nil)
    {
      app_id: 'woocommerce',
      access_token: store_params[:consumer_secret].presence || existing&.access_token,
      reference_id: store_params[:store_url] || existing&.reference_id,
      settings: store_settings(existing)
    }
  end

  def store_settings(existing)
    existing_settings = existing&.settings || {}
    {
      'name' => store_params[:name] || existing_settings['name'],
      'store_url' => store_params[:store_url] || existing_settings['store_url'],
      'consumer_key' => store_params[:consumer_key] || existing_settings['consumer_key']
    }
  end

  def persist_verified_store!(hook)
    raise ActiveRecord::RecordInvalid, hook unless hook.valid?

    WooCommerce::Client.new(hook: hook).verify_credentials!
    hook.save!
    render json: { store: store_payload(hook) }
  rescue WooCommerce::Client::Error, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def store_payload(hook)
    {
      id: hook.id,
      name: hook.settings['name'],
      store_url: hook.settings['store_url'],
      consumer_key: hook.settings['consumer_key']
    }
  end
end
