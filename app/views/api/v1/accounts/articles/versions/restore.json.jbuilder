json.payload do
  json.partial! 'api/v1/accounts/articles/article', article: @article
end
