json.payload do
  json.array! @signing_keys, partial: 'api/v1/accounts/inboxes/signing_keys/signing_key', as: :signing_key
end
