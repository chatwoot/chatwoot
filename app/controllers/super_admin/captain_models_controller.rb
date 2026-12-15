class SuperAdmin::CaptainModelsController < SuperAdmin::ApplicationController
  def update
    provider_settings = submitted(:provider_settings, Llm::Models.provider_setting_names)
    InstallationConfig.transaction do
      save('CAPTAIN_FEATURE_MODELS', submitted(:feature_models, Llm::Models.model_feature_keys), locked: true)
      save('CAPTAIN_FEATURE_REASONING_EFFORTS', submitted(:reasoning_efforts, Llm::Models.model_feature_keys), locked: true)
      save('CAPTAIN_LLM_PROVIDER_SETTINGS', provider_settings.except(*Llm::Config::OWN_CONFIGS.keys), locked: true)
      Llm::Config::OWN_CONFIGS.each { |setting, config_name| save(config_name, provider_settings[setting]) }
    end

    redirect_to super_admin_app_config_path(config: 'captain'), flash: { notice: t('super_admin.captain_models.saved') }
  rescue ActiveRecord::RecordInvalid => e
    redirect_to super_admin_app_config_path(config: 'captain'), flash: { alert: e.record.errors.full_messages.to_sentence }
  end

  private

  def submitted(key, allowed_names)
    params.fetch(key, {}).permit(*allowed_names).to_h.transform_values(&:strip).compact_blank
  end

  def save(name, value, locked: false)
    config = InstallationConfig.where(name: name).first_or_initialize(locked: locked)
    config.locked = true if locked
    config.update!(value: value.presence)
  end
end
