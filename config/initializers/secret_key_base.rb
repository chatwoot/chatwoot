require Rails.root.join('lib/secret_key_base_validator')

SecretKeyBaseValidator.validate!(Rails.application.secret_key_base) unless Rails.env.local?
