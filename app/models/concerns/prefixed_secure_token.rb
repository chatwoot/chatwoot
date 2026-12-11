# Works like has_secure_token, but the token starts with a fixed prefix.
# The prefix tells people and secret scanners what kind of secret a leaked value is.
module PrefixedSecureToken
  extend ActiveSupport::Concern

  class_methods do
    def prefixed_secure_token(attribute, prefix:, length:)
      before_create do
        self[attribute] = "#{prefix}#{self.class.generate_unique_secure_token(length: length)}" if self[attribute].blank?
      end
    end
  end
end
