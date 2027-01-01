module Enterprise::DataExports::Conversations::Options
  def available_columns
    columns = super
    columns += %w[sla_policy_name sla_status] if account.feature_enabled?('sla')
    columns += ['last_captain_handoff_at'] if account.feature_enabled?('captain_integration')
    columns
  end
end
