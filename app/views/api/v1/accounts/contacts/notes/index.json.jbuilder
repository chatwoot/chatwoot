json.meta do
  json.total_count @notes.total_count
  json.page @notes.current_page
  json.total_pages @notes.total_pages
end
json.payload do
  json.array! @notes do |note|
    json.partial! 'api/v1/models/note', formats: [:json], resource: note
  end
end
