json.meta do
  json.max_keys ContactIdentity::SigningKey::MAX_KEYS_PER_INBOX
end
json.payload do
  json.array! @signing_keys, partial: 'api/v1/accounts/inboxes/signing_keys/signing_key', as: :signing_key
end
