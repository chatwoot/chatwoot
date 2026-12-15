module SuperAdmin::CaptainModelsHelper
  def captain_model_option_groups(saved_providers, feature_keys: Llm::Models.configurable_features_by_surface.values.flatten)
    listed = feature_keys.flat_map { |feature_key| Llm::Models.models_for(feature_key) }.uniq
                         .map { |model| { id: model, name: Llm::Models.display_name_for(model), registry: false } }
    registry = Llm::Registry.models.select { |model| saved_providers.include?(model.provider) }
                            .map { |model| { id: Llm::Registry.reference(model), name: model.name, registry: true } }

    (listed + registry).group_by { |option| captain_provider_name(Llm::Models.provider_for(option[:id])) }
  end

  def captain_provider_name(provider)
    Llm::Models.providers.dig(provider, 'display_name') || provider
  end

  def captain_feature_name(feature_key)
    t("super_admin.captain_model_overrides.features.#{feature_key}", default: feature_key.humanize)
  end

  def captain_reasoning_effort_options(blank_label)
    [[blank_label, '']] + Llm::FeatureRouter::REASONING_EFFORTS.map { |effort| [captain_reasoning_effort_name(effort), effort] }
  end

  def captain_built_in_effort_label(feature_key)
    model = Llm::FeatureRouter.account_default(feature: feature_key)[:model]
    built_in = Llm::FeatureRouter.default_reasoning_effort(feature: feature_key, model: model)
    return t('super_admin.captain_models.reasoning.default') unless built_in

    t('super_admin.captain_models.reasoning.default_effort', effort: captain_reasoning_effort_name(built_in.to_s))
  end

  def captain_reasoning_effort_name(effort)
    t("super_admin.captain_models.reasoning.efforts.#{effort}", default: effort.humanize)
  end

  # The installation's model for the feature when its saved effort will not be sent to that model.
  def captain_model_without_saved_effort(feature_key, effort)
    return if effort.blank?

    model = Llm::FeatureRouter.account_default(feature: feature_key)[:model]
    model unless Llm::FeatureRouter.reasoning_effort(feature: feature_key, model: model) == effort.to_sym
  end

  # What a feature runs when its field is left blank, from the built-in default in config/llm.yml.
  def captain_built_in_default_label(feature_key)
    model = Llm::Models.default_model_for(feature_key)
    t('super_admin.captain_model_overrides.form.use_default', model: Llm::Models.display_name_for(model), model_id: model)
  end
end
