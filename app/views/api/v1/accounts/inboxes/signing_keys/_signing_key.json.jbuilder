json.id signing_key.id
# The secret is returned only when the key is created. The suffix lets an admin tell the keys apart.
json.secret_suffix signing_key.secret.last(4)
json.created_at signing_key.created_at.to_i
