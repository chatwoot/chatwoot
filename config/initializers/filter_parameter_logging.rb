# Be sure to restart your server when you modify this file.

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += [
  :service_account, :password, :secret, :_key, :auth, :crypt, :salt, :certificate, :otp, :access, :private, :protected, :ssn,
  :install_url, :otp_secret, :otp_code, :backup_code, :mfa_token, :otp_backup_codes
]

# Canned response `files` are signed blob ids, which open the file without a session.
Rails.application.config.filter_parameters += [/\Afiles\z/]

# Regex to filter all occurrences of 'token' in keys except for 'website_token'
filter_regex = /\A(?!.*\bwebsite_token\b).*token/i

# Apply the regex for filtering
Rails.application.config.filter_parameters += [filter_regex]
