json.partial! 'api/v1/accounts/inboxes/signing_keys/signing_key', signing_key: @signing_key
json.secret @signing_key.secret
