json.payload do
  json.partial! 'api/v1/accounts/articles/versions/version', version: @version
  json.content @version.content
end
