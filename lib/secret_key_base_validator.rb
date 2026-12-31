module SecretKeyBaseValidator
  PLACEHOLDERS = %w[
    replace_with_lengthy_secure_hex
    replace_with_your_own_secret_string
    replace_with_your_super_duper_secret_key_base
    wsedrfghjhygtfrdecfvbhnygtfvbtyftctdrxresxcygvujhb
    precompile_placeholder
    __SECRET_KEY_BASE_PLACEHOLDER__
    <long-secret-key>
  ].freeze

  WARNING = 'SECRET_KEY_BASE is set to a placeholder value from the Chatwoot setup files, ' \
            'so anyone who knows it can forge sessions and signed tokens. Generate a new value with ' \
            '`bundle exec rails secret`, set it as SECRET_KEY_BASE and restart Chatwoot. Changing it invalidates ' \
            'everything signed with the old value, such as super admin sessions, widget sessions and saved signed links.'.freeze

  def self.placeholder?(secret_key_base)
    PLACEHOLDERS.include?(secret_key_base.to_s.strip.delete(%q('")))
  end

  def self.warn_if_placeholder(secret_key_base)
    return unless placeholder?(secret_key_base)

    Rails.logger.warn(WARNING)
    warn("WARNING: #{WARNING}")
  end
end
