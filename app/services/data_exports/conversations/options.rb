class DataExports::Conversations::Options
  VERSION = 1
  REQUIRED_COLUMN = 'conversation_display_id'.freeze
  DEFAULT_COLUMNS = %w[conversation_display_id created_at inbox_name assignee_name status].freeze
  COLUMNS = %w[conversation_display_id created_at last_activity_at last_resolved_at inbox_name team_name assignee_name contact_name
               status priority labels contact_id channel contact_phone_number contact_email contact_country first_reply_at first_response_time_seconds
               resolution_time_seconds avg_next_response_time_seconds].freeze
  KEYS = %w[data_type columns filters include_message_history].freeze

  attr_reader :account, :filters, :columns

  def initialize(account:, options:)
    @account = account
    @options = options.stringify_keys
    @columns = @options.fetch('columns', DEFAULT_COLUMNS)
    @filters = normalize_filters(@options.fetch('filters', {}))
  end

  def validate!
    unless (@options.keys - KEYS).empty? && @options['data_type'] == 'conversations'
      raise DataExports::InvalidOptions, 'Unsupported conversation export options.'
    end
    raise DataExports::InvalidOptions, 'Invalid message history setting.' unless [true, false].include?(include_message_history?)
    raise DataExports::InvalidOptions, 'Invalid conversation columns.' unless valid_columns?

    DataExports::Conversations::Filters.new(account, filters).validate!
    self
  end

  def include_message_history?
    @options.fetch('include_message_history', false)
  end

  def stored_options
    { 'schema_version' => VERSION, 'columns' => columns, 'include_message_history' => include_message_history?, 'filters' => filters }
  end

  def available_columns
    COLUMNS
  end

  private

  def normalize_filters(filters)
    return filters unless filters.is_a?(Hash)

    filters.to_h do |key, values|
      if DataExports::Conversations::Filters::OPTIONAL.include?(key) && values.is_a?(Array)
        values = values.map { |value| value == 'none' ? nil : value }
      end
      [key, values]
    end
  end

  def valid_columns?
    columns.is_a?(Array) && columns.first == REQUIRED_COLUMN && columns.uniq == columns && (columns - available_columns).empty?
  end
end

DataExports::Conversations::Options.prepend_mod_with('DataExports::Conversations::Options')
