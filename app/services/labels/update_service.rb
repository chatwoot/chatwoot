class Labels::UpdateService
  LABEL_ACTIONS = %w[add_label remove_label].freeze

  pattr_initialize [:new_label_title!, :old_label_title!, :account_id!]

  def perform
    update_tagged_conversations
    update_tagged_contacts
    update_automation_rules
    update_macros
    update_custom_filters
  end

  private

  def update_tagged_conversations
    tagged_conversations.find_in_batches do |conversation_batch|
      conversation_batch.each do |conversation|
        conversation.label_list.remove(old_label_title)
        conversation.label_list.add(new_label_title)
        conversation.save!
      end
    end
  end

  def update_tagged_contacts
    tagged_contacts.find_in_batches do |contact_batch|
      contact_batch.each do |contact|
        contact.label_list.remove(old_label_title)
        contact.label_list.add(new_label_title)
        contact.save!
      end
    end
  end

  def update_automation_rules
    account.automation_rules.find_each do |rule|
      conditions = rule.conditions.map { |condition| update_condition(condition) }
      actions = rule.actions.map { |action| update_action(action) }
      next if conditions == rule.conditions && actions == rule.actions

      rule.update_columns(conditions: conditions, actions: actions, updated_at: Time.current)
    end
  end

  def update_macros
    account.macros.find_each do |macro|
      actions = macro.actions.map { |action| update_action(action) }
      next if actions == macro.actions

      macro.update_columns(actions: actions, updated_at: Time.current)
    end
  end

  def update_custom_filters
    account.custom_filters.find_each do |custom_filter|
      query = update_custom_filter_query(custom_filter.query)
      next if query == custom_filter.query

      custom_filter.update_columns(query: query, updated_at: Time.current)
    end
  end

  def update_condition(condition)
    return condition unless condition['attribute_key'] == 'labels' && condition.key?('values')

    condition.merge('values' => replace_label_title(condition['values']))
  end

  def update_action(action)
    return action unless LABEL_ACTIONS.include?(action['action_name']) && action.key?('action_params')

    action.merge('action_params' => replace_label_title(action['action_params']))
  end

  def update_custom_filter_query(query)
    case query
    when Array
      query.map { |item| update_custom_filter_query(item) }
    when Hash
      update_condition(
        query.to_h do |key, value|
          [key, key.to_s == 'labels' ? replace_label_title(value) : update_custom_filter_query(value)]
        end
      )
    else
      query
    end
  end

  def replace_label_title(value)
    case value
    when Array
      value.map { |title| replace_label_title(title) }
    when Hash
      value.transform_values { |item| replace_label_title(item) }
    when String
      value == old_label_title ? new_label_title : value
    else
      value
    end
  end

  def tagged_conversations
    account.conversations.tagged_with(old_label_title)
  end

  def tagged_contacts
    account.contacts.tagged_with(old_label_title)
  end

  def account
    @account ||= Account.find(account_id)
  end
end
