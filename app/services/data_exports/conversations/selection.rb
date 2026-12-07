class DataExports::Conversations::Selection
  def initialize(account:, filters:)
    @account = account
    @filters = filters
  end

  def scope
    matching_conversations.order(created_at: :desc, id: :desc)
  end

  def each_id_batch(size:)
    matching_conversations.select(:id).find_in_batches(batch_size: size, order: :desc) do |conversations|
      yield conversations.map(&:id)
    end
  end

  private

  def matching_conversations
    records = @account.conversations
    @filters.each { |key, values| records = apply(records, key, values) }
    records
  end

  def apply(records, key, values)
    case key
    when 'label_ids' then by_label(records, values)
    when 'assignee_ids' then by_assignee(records, values)
    when 'created_at' then created_between(records, values)
    else
      column = { 'inbox_ids' => :inbox_id, 'team_ids' => :team_id, 'statuses' => :status, 'priorities' => :priority }.fetch(key)
      records.where(column => values)
    end
  end

  def by_label(records, ids)
    names = @account.labels.where(id: ids.compact).select(:title)
    tag_ids = ActsAsTaggableOn::Tag.where(name: names).select(:id)
    tagging = ActsAsTaggableOn::Tagging.where(context: 'labels', taggable_type: 'Conversation', tag_id: tag_ids)
    labeled = records.where(id: tagging.select(:taggable_id))
    ids.include?(nil) ? labeled.or(records.where(cached_label_list: [nil, ''])) : labeled
  end

  def by_assignee(records, ids)
    assigned = records.where(assignee_id: ids.compact)
    ids.include?(nil) ? assigned.or(records.unassigned) : assigned
  end

  def created_between(records, bounds)
    lower = Time.iso8601(bounds.fetch('gte')) if bounds.key?('gte')
    upper = Time.iso8601(bounds.fetch('lt')) if bounds.key?('lt')
    records.where(created_at: lower...upper)
  end
end
