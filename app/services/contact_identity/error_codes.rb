# Stable codes for identity errors. A page or a client matches on the code, so the message can change or be translated.
# The widget endpoints and the client API identify endpoint read their codes from here.
module ContactIdentity::ErrorCodes
  INVALID_IDENTITY_TOKEN = 'invalid_identity_token'.freeze
  IDENTITY_TOKEN_REQUIRED = 'identity_token_required'.freeze
end
