class DataExports::Conversations::Rows
  PROFILE = { 'contact_name' => :name, 'contact_id' => :id, 'contact_phone_number' => :phone_number, 'contact_email' => :email }.freeze
  READERS = { 'conversation_id' => :id, 'conversation_display_id' => :display_id, 'first_reply_at' => :first_reply_created_at,
              'labels' => :cached_label_list_array, 'status' => :status, 'priority' => :priority,
              'created_at' => :created_at, 'last_activity_at' => :last_activity_at }.freeze
  PRELOADS = { 'channel' => { inbox: :channel }, 'inbox_name' => :inbox, 'team_name' => :team,
               'assignee_name' => [:assignee, :ai_assignee] }.freeze

  def initialize(account:, columns:)
    @account = account
    @columns = columns
  end

  def for_ids(ids)
    conversations = @account.conversations.where(id: ids).preload(associations).index_by(&:id)
    facts = measured_values(ids)
    ids.filter_map do |id|
      conversation = conversations[id]
      next unless conversation

      @columns.index_with do |key|
        value = facts.fetch(id, {}).fetch(key) { attribute(conversation, key) }
        value.respond_to?(:iso8601) ? value.utc.iso8601(6) : value
      end
    end
  end

  private

  def associations
    result = PRELOADS.slice(*@columns).values.flatten(1)
    result << :contact if @columns.intersect?(PROFILE.keys + ['contact_country'])
    result
  end

  def measured_values(ids)
    DataExports::Conversations::Measurements.new(@account, ids, @columns).values
  end

  def attribute(record, key)
    return record.contact.public_send(PROFILE.fetch(key)) if PROFILE.key?(key)

    return record.contact.additional_attributes['country'] if key == 'contact_country'
    return record.public_send(READERS.fetch(key)) if READERS.key?(key)

    associated_attribute(record, key)
  end

  def associated_attribute(record, key)
    case key
    when 'inbox_name' then record.inbox.name
    when 'channel' then record.inbox.inbox_type
    when 'team_name' then record.team&.name
    when 'assignee_name' then record.assigned_entity&.name
    end
  end
end

DataExports::Conversations::Rows.prepend_mod_with('DataExports::Conversations::Rows')
