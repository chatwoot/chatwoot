module Enterprise::Account::PlanUsageAndLimits # rubocop:disable Metrics/ModuleLength
  CAPTAIN_RESPONSES = 'captain_responses'.freeze
  CAPTAIN_DOCUMENTS = 'captain_documents'.freeze
  CAPTAIN_RESPONSES_USAGE = 'captain_responses_usage'.freeze
  CAPTAIN_RESPONSES_USAGE_ALERTED = 'captain_responses_usage_alerted'.freeze
  CAPTAIN_DOCUMENTS_USAGE = 'captain_documents_usage'.freeze
  CAPTAIN_RESPONSES_USAGE_ALERT_THRESHOLD = 0.8
  TRIAL_PERIOD = 15.days

  def usage_limits
    {
      agents: agent_limits.to_i,
      inboxes: get_limits(:inboxes).to_i,
      captain: {
        documents: get_captain_limits(:documents),
        responses: get_captain_limits(:responses)
      }
    }
  end

  def increment_response_usage
    return unless ChatwootApp.chatwoot_cloud?

    alert_usage = with_lock do
      increment_custom_attribute(CAPTAIN_RESPONSES_USAGE)
      next unless captain_response_usage_alert_required?

      update_custom_attribute(CAPTAIN_RESPONSES_USAGE_ALERTED, true)
      response_limits = usage_limits[:captain][:responses]
      { consumed: response_limits[:consumed], remaining: response_limits[:current_available] }
    end

    return if alert_usage.blank?

    ActiveRecord.after_all_transactions_commit { enqueue_captain_response_usage_alert(alert_usage) }
  end

  def reset_response_usage
    # rubocop:disable Rails/SkipsModelValidations
    Account.where(id: id).update_all([
                                       "custom_attributes = jsonb_set(jsonb_set(COALESCE(custom_attributes, '{}'), " \
                                       'ARRAY[:usage_key], :usage::jsonb), ARRAY[:alert_key], :alerted::jsonb)',
                                       {
                                         usage_key: CAPTAIN_RESPONSES_USAGE,
                                         usage: 0.to_json,
                                         alert_key: CAPTAIN_RESPONSES_USAGE_ALERTED,
                                         alerted: false.to_json
                                       }
                                     ])
    # rubocop:enable Rails/SkipsModelValidations
    custom_attributes[CAPTAIN_RESPONSES_USAGE] = 0
    custom_attributes[CAPTAIN_RESPONSES_USAGE_ALERTED] = false
  end

  def update_document_usage
    update_custom_attribute(CAPTAIN_DOCUMENTS_USAGE, captain_documents.count)
  end

  def email_transcript_enabled?
    return current_billing_plan.present? if shopify_billing?

    default_plan = InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLANS')&.value&.first
    return true if default_plan.blank?

    plan_name.present? && plan_name != default_plan['name']
  end

  # Paid plans get Embedded Signup through the plan feature flag; default plan accounts get it during their trial.
  def whatsapp_embedded_signup_enabled?
    return true unless ChatwootApp.chatwoot_cloud?
    return true if feature_enabled?('whatsapp_embedded_signup_inbox_creation')

    free_plan? && created_at > TRIAL_PERIOD.ago
  end

  def email_rate_limit
    account_limit || plan_email_limit || global_limit || default_limit
  end

  def subscribed_features
    return current_billing_plan&.fetch('features', []) || [] if shopify_billing?

    plan_features = InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLAN_FEATURES')&.value
    return [] if plan_features.blank?

    plan_features[plan_name]
  end

  def captain_monthly_limit
    default_limits = default_captain_limits

    {
      documents: self[:limits][CAPTAIN_DOCUMENTS] || default_limits['documents'],
      responses: self[:limits][CAPTAIN_RESPONSES] || default_limits['responses']
    }.with_indifferent_access
  end

  private

  def captain_response_usage_alert_required?
    return false if custom_attributes[CAPTAIN_RESPONSES_USAGE_ALERTED]
    return false unless feature_enabled?('captain_integration')

    response_limits = usage_limits[:captain][:responses]
    response_limits[:total_count].positive? &&
      response_limits[:consumed].fdiv(response_limits[:total_count]) > CAPTAIN_RESPONSES_USAGE_ALERT_THRESHOLD
  end

  def enqueue_captain_response_usage_alert(usage)
    AdministratorNotifications::CaptainNotificationMailer
      .with(account: self)
      .response_usage_alert(**usage)
      .deliver_later
  rescue StandardError => e
    Rails.logger.error("Captain response usage alert enqueue failed for account #{id}: #{e.class} - #{e.message}")
  end

  def get_captain_limits(type)
    total_count = captain_monthly_limit[type.to_s].to_i

    consumed = if type == :documents
                 custom_attributes[CAPTAIN_DOCUMENTS_USAGE].to_i || 0
               else
                 custom_attributes[CAPTAIN_RESPONSES_USAGE].to_i || 0
               end

    consumed = 0 if consumed.negative?

    {
      total_count: total_count,
      current_available: (total_count - consumed).clamp(0, total_count),
      consumed: consumed
    }
  end

  def plan_email_limit
    return shopify_plan_limits.fetch('emails', 0) if shopify_billing?

    base_limit = plan_base_email_limit
    return nil if base_limit.nil?
    return base_limit if free_plan?

    base_limit * [agent_limits.to_i, 1].max
  end

  def plan_base_email_limit
    config = InstallationConfig.find_by(name: 'ACCOUNT_EMAILS_PLAN_LIMITS')&.value
    return nil if config.blank? || plan_name.blank?

    parsed = config.is_a?(String) ? JSON.parse(config) : config
    parsed[plan_name.downcase]&.to_i
  rescue StandardError
    nil
  end

  def free_plan?
    return false if shopify_billing?

    default_plan = InstallationConfig.find_by(name: 'CHATWOOT_CLOUD_PLANS')&.value&.first
    default_plan.present? && plan_name&.downcase == default_plan['name']&.downcase
  end

  def default_captain_limits
    shopify_billing? ? shopify_captain_limits : stripe_captain_limits
  end

  def stripe_captain_limits
    max_limits = { documents: ChatwootApp.max_limit, responses: ChatwootApp.max_limit }.with_indifferent_access
    zero_limits = { documents: 0, responses: 0 }.with_indifferent_access
    plan_quota = InstallationConfig.find_by(name: 'CAPTAIN_CLOUD_PLAN_LIMITS')&.value

    # If there are no limits configured, we allow max usage
    return max_limits if plan_quota.blank?

    # if there is plan_quota configred, but plan_name is not present, we return zero limits
    return zero_limits if plan_name.blank?

    begin
      # Now we parse the plan_quota and return the limits for the plan name
      # but if there's no plan_name present in the plan_quota, we return zero limits
      plan_quota = JSON.parse(plan_quota) if plan_quota.present?
      plan_quota[plan_name.downcase] || zero_limits
    rescue StandardError
      # if there's any error in parsing the plan_quota, we return max limits
      # this is to ensure that we don't block the user from using the product
      max_limits
    end
  end

  def shopify_captain_limits
    {
      documents: shopify_plan_limits.fetch('captain_documents', 0),
      responses: shopify_plan_limits.fetch('captain_responses', 0)
    }.with_indifferent_access
  end

  def plan_name
    custom_attributes['plan_name']
  end

  def agent_limits
    subscribed_quantity = custom_attributes['subscribed_quantity'] unless shopify_billing?
    subscribed_quantity || get_limits(:agents)
  end

  def get_limits(limit_name)
    config_name = "ACCOUNT_#{limit_name.to_s.upcase}_LIMIT"
    return self[:limits][limit_name.to_s] if self[:limits][limit_name.to_s].present?
    return shopify_plan_limits.fetch(limit_name.to_s, 0) if shopify_billing?

    return GlobalConfig.get(config_name)[config_name] if GlobalConfig.get(config_name)[config_name].present?

    ChatwootApp.max_limit
  end

  def shopify_billing?
    billing_provider == 'shopify'
  end

  def current_billing_plan
    Enterprise::Billing::PlanConfiguration.current_plan(self)
  end

  def shopify_plan_limits
    current_billing_plan&.fetch('limits', {}) || {}
  end

  # Atomic jsonb_set to avoid clobbering concurrent writes to other custom_attributes keys.
  # Goes through Account relation (rather than raw connection) so shard routing is respected.
  # rubocop:disable Rails/SkipsModelValidations
  def update_custom_attribute(key, value)
    Account.where(id: id).update_all([
                                       "custom_attributes = jsonb_set(COALESCE(custom_attributes, '{}'), ARRAY[:key], :value::jsonb)",
                                       { key: key, value: value.to_json }
                                     ])
    custom_attributes[key] = value
    clear_attribute_changes([:custom_attributes])
  end

  def increment_custom_attribute(key)
    Account.where(id: id).update_all([
                                       "custom_attributes = jsonb_set(COALESCE(custom_attributes, '{}'), ARRAY[:key], " \
                                       '(COALESCE((custom_attributes ->> :key)::int, 0) + 1)::text::jsonb)',
                                       { key: key }
                                     ])
    custom_attributes[key] = custom_attributes[key].to_i + 1
    clear_attribute_changes([:custom_attributes])
  end

  # rubocop:enable Rails/SkipsModelValidations

  def validate_limit_keys
    errors.add(:limits, ': Invalid data') unless self[:limits].is_a? Hash
    self[:limits] = {} if self[:limits].blank?

    limit_schema = {
      'type' => 'object',
      'properties' => {
        'inboxes' => { 'type': 'number' },
        'agents' => { 'type': 'number' },
        'captain_responses' => { 'type': 'number' },
        'captain_documents' => { 'type': 'number' },
        'emails' => { 'type': 'number' }
      },
      'required' => [],
      'additionalProperties' => false
    }

    errors.add(:limits, ': Invalid data') unless JSONSchemer.schema(limit_schema).valid?(self[:limits])
  end
end
