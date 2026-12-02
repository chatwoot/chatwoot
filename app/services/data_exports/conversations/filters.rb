class DataExports::Conversations::Filters
  DATES = %w[created_at last_activity_at resolved_at].freeze
  ASSOCIATIONS = { 'inbox_ids' => :inboxes, 'team_ids' => :teams, 'assignee_ids' => :users, 'label_ids' => :labels }.freeze
  OPTIONAL = %w[team_ids assignee_ids label_ids priorities].freeze

  def initialize(account, filters)
    @account = account
    @filters = filters
  end

  def validate!
    raise ArgumentError, 'Expected a conversation filter object.' unless @filters.is_a?(Hash)

    @filters.each do |key, values|
      next if valid_filter?(key, values)

      raise ArgumentError, "Invalid conversation filter: #{key}."
    end
  end

  private

  def valid_filter?(key, values)
    return valid_range?(values) if DATES.include?(key)
    return false unless valid_choices?(key, values)

    choices = values.compact
    return (choices - Conversation.statuses.keys).empty? if key == 'statuses'
    return (choices - Conversation.priorities.keys).empty? if key == 'priorities'

    valid_associations?(key, choices)
  end

  def valid_choices?(key, values)
    values.is_a?(Array) && values.present? && (OPTIONAL.include?(key) || values.exclude?(nil))
  end

  def valid_associations?(key, choices)
    return false unless ASSOCIATIONS.key?(key) && choices.all? { |id| id.is_a?(Integer) && id.positive? }

    @account.public_send(ASSOCIATIONS.fetch(key)).where(id: choices).distinct.count(:id) == choices.uniq.size
  end

  def valid_bounds?(values)
    values.is_a?(Hash) && values.present? && (values.keys - %w[gte lt]).empty?
  end

  def valid_range?(values)
    return false unless valid_bounds?(values)

    bounds = values.transform_values do |stamp|
      return false unless stamp.is_a?(String) && stamp.match?(/[Tt].+Z\z/)

      DateTime.rfc3339(stamp)
    end
    bounds.size == 1 || bounds.fetch('gte') < bounds.fetch('lt')
  rescue ArgumentError
    false
  end
end
