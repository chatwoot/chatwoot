retryable = retryable_export_ids(@data_exports)
json.payload do
  json.array! @data_exports do |data_export|
    json.partial! 'api/v1/accounts/data_exports/data_export', data_export: data_export, can_retry: retryable.include?(data_export.id)
  end
end
json.has_more @has_more
json.capacity @capacity if @capacity
json.code @error_code if @error_code
