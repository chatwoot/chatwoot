json.extract! data_export, :id, :name, :data_type, :status, :processed_records, :total_records,
              :error_message, :created_at, :updated_at, :started_at, :completed_at, :artifacts_expired_at
conversation = data_export.data_type == 'conversations'
options = data_export.export_options
json.export_options conversation ? options.slice('filters', 'columns', 'include_message_history') : options
json.file_format conversation && options['include_message_history'] ? 'zip' : 'csv'
json.expires_at data_export.expires_at
json.can_retry data_export.retryable?
json.initiated_by data_export.initiated_by&.slice(:id, :name, :email)
json.stalled data_export.stalled?
json.downloadable data_export.downloadable?
json.can_rerun !conversation && (data_export.completed? || data_export.failed? || data_export.stalled?)
