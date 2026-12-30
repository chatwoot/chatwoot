class WooCommerce::FeatureGate
  ACCOUNT_FEATURE = 'woocommerce_integration'.freeze

  def self.enabled?(account:)
    account.feature_enabled?(ACCOUNT_FEATURE)
  end
end
