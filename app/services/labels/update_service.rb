class Labels::UpdateService
  pattr_initialize [:new_label_title!, :old_label_title!, :account_id!]

  LABEL_ACTION_NAMES = %w[add_label remove_label].freeze

  def perform
    update_label_references

    tagged_conversations.find_in_batches do |conversation_batch|
      conversation_batch.each do |conversation|
        conversation.label_list.remove(old_label_title)
        conversation.label_list.add(new_label_title)
        conversation.save!
      end
    end

    tagged_contacts.find_in_batches do |contact_batch|
      contact_batch.each do |contact|
        contact.label_list.remove(old_label_title)
        contact.label_list.add(new_label_title)
        contact.save!
      end
    end
  end

  private

  def update_label_references
    update_automation_rules
    update_macros
    update_custom_filters
  end

  def update_automation_rules
    account.automation_rules.find_each do |automation_rule|
      conditions = rename_label_filter_values(automation_rule.conditions)
      actions = rename_label_action_params(automation_rule.actions)
      next if conditions == automation_rule.conditions && actions == automation_rule.actions

      automation_rule.update!(conditions: conditions, actions: actions)
    end
  end

  def update_macros
    account.macros.find_each do |macro|
      actions = rename_label_action_params(macro.actions)
      macro.update!(actions: actions) if actions != macro.actions
    end
  end

  def update_custom_filters
    account.custom_filters.find_each do |custom_filter|
      query = rename_label_filter_query(custom_filter.query)
      custom_filter.update!(query: query) if query != custom_filter.query
    end
  end

  def rename_label_filter_query(query)
    if query['payload'].is_a?(Array)
      query.merge('payload' => rename_label_filter_values(query['payload']))
    elsif query['labels'].is_a?(Array)
      query.merge('labels' => rename_label_values(query['labels']))
    else
      query
    end
  end

  def rename_label_filter_values(filters)
    return filters if filters.blank?

    filters.map do |filter|
      next filter unless filter['attribute_key'] == 'labels'

      filter.merge('values' => rename_label_values(filter['values']))
    end
  end

  def rename_label_action_params(actions)
    return actions if actions.blank?

    actions.map do |action|
      next action unless LABEL_ACTION_NAMES.include?(action['action_name'])

      action.merge('action_params' => rename_label_values(action['action_params']))
    end
  end

  def rename_label_values(values)
    return values unless values.is_a?(Array)

    values.map { |value| value == old_label_title ? new_label_title : value }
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
