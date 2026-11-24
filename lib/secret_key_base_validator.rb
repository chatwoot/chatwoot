module SecretKeyBaseValidator
  PLACEHOLDERS = %w[
    replace_with_lengthy_secure_hex
    replace_with_your_own_secret_string
    replace_with_your_super_duper_secret_key_base
    wsedrfghjhygtfrdecfvbhnygtfvbtyftctdrxresxcygvujhb
    precompile_placeholder
    <long-secret-key>
  ].freeze

  def self.validate!(secret_key_base)
    return unless PLACEHOLDERS.include?(secret_key_base.to_s.strip.delete(%q('")))

    raise ArgumentError, 'SECRET_KEY_BASE is set to a placeholder value from the Chatwoot setup files. ' \
                         'Generate a new value with `bundle exec rails secret`, set it as SECRET_KEY_BASE ' \
                         'and restart Chatwoot. Changing it signs out existing sessions.'
  end
end
