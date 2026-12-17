json.id version.id
json.article_id version.article_id
json.title version.title
json.created_at version.created_at.to_i

if version.user.present?
  json.user do
    json.id version.user.id
    json.name version.user.name
    json.available_name version.user.available_name
    json.thumbnail version.user.avatar_url
  end
else
  json.user nil
end
