json.payload do
  json.array! @versions, partial: 'api/v1/accounts/articles/versions/version', as: :version
end
