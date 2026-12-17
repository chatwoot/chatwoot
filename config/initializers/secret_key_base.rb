require Rails.root.join('lib/secret_key_base_validator')

SecretKeyBaseValidator.warn_if_placeholder(Rails.application.secret_key_base) unless Rails.env.local?
