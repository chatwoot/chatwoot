class SuperAdmin::CaptainModelsController < SuperAdmin::ApplicationController
  def update
    feature_models = submitted(:feature_models, Llm::Models.model_feature_keys)
    reasoning_efforts = submitted(:reasoning_efforts, Llm::Models.model_feature_keys)
    provider_settings = submitted(:provider_settings, Llm::Models.provider_setting_names)

    validation = Llm::ProviderCredentialValidator.validate_changes(
      submitted_settings: provider_settings,
      feature_models: feature_models
    )
    return redirect_to_captain_config(alert: validation.errors.to_sentence) unless validation.valid?

    save_settings(feature_models: feature_models, reasoning_efforts: reasoning_efforts, provider_settings: provider_settings)
    redirect_to_captain_config(**success_flash(validation.warnings))
  rescue ActiveRecord::RecordInvalid => e
    redirect_to_captain_config(alert: e.record.errors.full_messages.to_sentence)
  end

  private

  def save_settings(feature_models:, reasoning_efforts:, provider_settings:)
    InstallationConfig.transaction do
      save('CAPTAIN_FEATURE_MODELS', feature_models, locked: true)
      save('CAPTAIN_FEATURE_REASONING_EFFORTS', reasoning_efforts, locked: true)
      save('CAPTAIN_LLM_PROVIDER_SETTINGS', provider_settings.except(*Llm::Config::OWN_CONFIGS.keys), locked: true)
      Llm::Config::OWN_CONFIGS.each { |setting, config_name| save(config_name, provider_settings[setting]) }
    end
  end

  def success_flash(warnings)
    return { notice: t('super_admin.captain_models.saved') } if warnings.empty?

    { alert: t('super_admin.captain_models.saved_with_warnings', warnings: warnings.to_sentence) }
  end

  def redirect_to_captain_config(**flash_messages)
    redirect_to super_admin_app_config_path(config: 'captain'), flash: flash_messages
  end

  def submitted(key, allowed_names)
    params.fetch(key, {}).permit(*allowed_names).to_h.transform_values(&:strip).compact_blank
  end

  def save(name, value, locked: false)
    config = InstallationConfig.where(name: name).first_or_initialize(locked: locked)
    config.locked = true if locked
    config.update!(value: value.presence)
  end
end
