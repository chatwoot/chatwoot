json.dpa_signing_url InstallationConfig.find_by(name: 'CHATWOOT_DPA_SIGNING_URL')&.value.presence
json.billing_help Enterprise::Billing::BillingHelp.for_account(@account)
