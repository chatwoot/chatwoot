module Enterprise::Account::DefaultFeatures
  WHATSAPP_EMBEDDED_SIGNUP = 'whatsapp_embedded_signup_inbox_creation'.freeze

  private

  def enable_default_features
    super
    enable_features('captain_integration') if ChatwootApp.self_hosted_paid?
    enable_whatsapp_embedded_signup if ChatwootApp.chatwoot_cloud?
  end

  # Recorded as manually managed so plan reconciliation keeps it on the default plan.
  def enable_whatsapp_embedded_signup
    enable_features(WHATSAPP_EMBEDDED_SIGNUP)
    internal_attributes['manually_managed_features'] = Array(internal_attributes['manually_managed_features']) | [WHATSAPP_EMBEDDED_SIGNUP]
  end
end
