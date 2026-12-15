require 'administrate/field/base'

class CaptainModelOverridesField < Administrate::Field::Base
  def feature_rows
    build_feature_rows(Llm::Models.feature_keys)
  end

  def internal_feature_rows
    build_feature_rows(Llm::Models.internal_feature_keys)
  end

  private

  def build_feature_rows(feature_keys)
    feature_keys.map do |feature_key|
      route_attrs = route_attributes(feature_key)
      route_attrs.merge(saved_attributes(feature_key, resolved_effort: route_attrs[:reasoning_effort]))
    end
  end

  # What the account runs for the feature.
  def route_attributes(feature_key)
    route = Llm::FeatureRouter.resolve(feature: feature_key, account: resource)

    {
      key: feature_key,
      name: feature_name(feature_key),
      provider: provider_label(route[:provider]),
      provider_id: route[:provider],
      model: Llm::Models.display_name_for(route[:model]),
      model_id: route[:model],
      reasoning_effort: Llm::FeatureRouter.reasoning_effort(feature: feature_key, model: route[:model], account: resource)&.to_s,
      source: route[:source],
      source_label: source_label(route[:source])
    }
  end

  def saved_attributes(feature_key, resolved_effort:)
    selected_effort = resource.captain_reasoning_efforts&.[](feature_key).presence

    {
      selected_override: resource.captain_models&.[](feature_key).presence,
      selected_reasoning_effort: selected_effort,
      reasoning_effort_configurable: Llm::Models.features.dig(feature_key, 'openai_only').blank?,
      reasoning_effort_not_sent: selected_effort.present? && selected_effort != resolved_effort
    }
  end

  def provider_label(provider_id)
    Llm::Models.providers.dig(provider_id, 'display_name') || provider_id
  end

  def feature_name(feature_key)
    I18n.t("super_admin.captain_model_overrides.features.#{feature_key}", default: feature_key.humanize)
  end

  def source_label(source)
    I18n.t("super_admin.captain_model_overrides.sources.#{source}")
  end
end
