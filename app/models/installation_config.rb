# == Schema Information
#
# Table name: installation_configs
#
#  id               :bigint           not null, primary key
#  locked           :boolean          default(TRUE), not null
#  name             :string           not null
#  serialized_value :jsonb            not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#
# Indexes
#
#  index_installation_configs_on_name                 (name) UNIQUE
#  index_installation_configs_on_name_and_created_at  (name,created_at) UNIQUE
#
class InstallationConfig < ApplicationRecord
  RESTART_REQUIRED_CONFIG_KEYS = %w[
    LANGFUSE_BASE_URL
    LANGFUSE_PUBLIC_KEY
    LANGFUSE_SECRET_KEY
    OTEL_PROVIDER
  ].freeze

  MOBILE_APP_VERSION_CONFIG_KEYS = %w[MOBILE_APP_MIN_IOS_VERSION MOBILE_APP_MIN_ANDROID_VERSION].freeze
  # MAJOR.MINOR.PATCH without leading zeros, as semantic versioning requires.
  # Valid: 4.9.12, 10.0.0. Invalid: 4.9, 4.09.1, v4.9.12, 4.9.12-beta.
  MOBILE_APP_VERSION_FORMAT = /\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\z/

  # https://stackoverflow.com/questions/72970170/upgrading-to-rails-6-1-6-1-causes-psychdisallowedclass-tried-to-load-unspecif
  # https://discuss.rubyonrails.org/t/cve-2022-32224-possible-rce-escalation-bug-with-serialized-columns-in-active-record/81017
  # FIX ME : fixes breakage of installation config. we need to migrate.
  # Fix configuration in application.rb
  serialize :serialized_value, coder: YAML, type: ActiveSupport::HashWithIndifferentAccess, default: {}.with_indifferent_access

  before_validation :set_lock
  validates :name, presence: true
  validate :saml_sso_users_check, if: -> { name == 'ENABLE_SAML_SSO_LOGIN' }
  validate :mobile_app_version_format, if: -> { name.in?(MOBILE_APP_VERSION_CONFIG_KEYS) }
  validate :instagram_login_method, if: -> { name == 'INSTAGRAM_LOGIN_METHOD' }
  validate :captain_feature_models, if: -> { name == 'CAPTAIN_FEATURE_MODELS' }
  validate :captain_feature_reasoning_efforts, if: -> { name == 'CAPTAIN_FEATURE_REASONING_EFFORTS' }

  # TODO: Get rid of default scope
  # https://stackoverflow.com/a/1834250/939299
  default_scope { order(created_at: :desc) }
  scope :editable, -> { where(locked: false) }

  after_destroy :invalidate_cache_after_commit
  after_save :invalidate_cache_after_commit, if: -> { saved_change_to_name? || saved_change_to_serialized_value? }

  def value
    serialized_value[:value]
  end

  def value=(value_to_assigned)
    self.serialized_value = {
      value: value_to_assigned
    }.with_indifferent_access
  end

  private

  def instagram_login_method
    return if value.blank? || %w[instagram_login unified_login].include?(value)

    errors.add(:value, :inclusion)
  end

  def captain_feature_models
    value.to_h.each do |feature_key, model|
      next if Llm::Models.feature?(feature_key) && Llm::Models.selectable_model_for?(feature_key, model)

      errors.add(:base, "#{model} is not a model that #{feature_key} can use")
    end
  end

  def captain_feature_reasoning_efforts
    value.to_h.each do |feature_key, effort|
      next if Llm::Models.feature?(feature_key) && Llm::FeatureRouter::REASONING_EFFORTS.include?(effort)

      errors.add(:base, "#{effort} is not a reasoning effort that #{feature_key} can use")
    end
  end

  def set_lock
    self.locked = true if locked.nil?
  end

  def invalidate_cache_after_commit
    config_names = destroyed? ? [name_in_database] : (saved_change_to_name || [name])
    config_names = config_names.compact
    return if config_names.empty?

    self.class.current_transaction.after_commit { GlobalConfig.invalidate_cache(*config_names) }
  end

  def saml_sso_users_check
    return unless value == false || value == 'false'
    return unless User.exists?(provider: 'saml')

    errors.add(:base, 'Cannot disable SAML SSO login while users are using SAML authentication')
  end

  def mobile_app_version_format
    return if value.blank? || value.to_s.match?(MOBILE_APP_VERSION_FORMAT)

    errors.add(:base, "#{value} is not a valid app version. Use a version like 4.10.0.")
  end
end

InstallationConfig.prepend_mod_with('InstallationConfig')
