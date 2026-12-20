class Labels::UpdateService
  LABEL_ACTIONS = %w[add_label remove_label].freeze

  pattr_initialize [:new_label_title!, :old_label_title!, :account_id!]

  def perform
    update_automation_rules
    update_macros
    update_custom_filters
    retag(account.conversations.tagged_with(old_label_title))
    retag(account.contacts.tagged_with(old_label_title))
  end

  private

  def retag(records)
    records.find_each do |record|
      record.label_list.remove(old_label_title)
      record.label_list.add(new_label_title)
      record.save!
    end
  end

  def update_automation_rules
    rewrite_references(account.automation_rules) do |rule|
      conditions = rename_conditions(rule.conditions)
      actions = rename_actions(rule.actions)
      next if conditions == rule.conditions && actions == rule.actions

      { conditions: conditions, actions: actions }
    end
  end

  def update_macros
    rewrite_references(account.macros) do |macro|
      actions = rename_actions(macro.actions)
      { actions: actions } if actions != macro.actions
    end
  end

  def update_custom_filters
    rewrite_references(account.custom_filters) do |filter|
      query = filter.query.dup
      next unless query.is_a?(Hash)

      query['payload'] = rename_conditions(query['payload']) if query['payload'].is_a?(Array)
      query['labels'] = rename_values(query['labels']) if query.key?('labels')
      { query: query } if query != filter.query
    end
  end

  def rewrite_references(records)
    records.find_each do |candidate|
      next unless yield(candidate)

      records.transaction do
        record = records.lock.find_by(id: candidate.id)
        next unless record

        changes = yield(record)
        save_references(record, changes) if changes
      end
    end
  end

  def save_references(record, changes)
    return record.update!(changes) unless record.is_a?(AutomationRule)

    # A rule edit would cancel queued executions and revalidate unrelated template actions.
    record.update_columns(changes.merge(updated_at: Time.current)) # rubocop:disable Rails/SkipsModelValidations
  end

  def rename_conditions(conditions)
    conditions.map do |condition|
      next condition unless condition.is_a?(Hash) && condition['attribute_key'] == 'labels' && condition.key?('values')

      condition.merge('values' => rename_values(condition['values']))
    end
  end

  def rename_actions(actions)
    actions.map do |action|
      next action unless LABEL_ACTIONS.include?(action['action_name']) && action.key?('action_params')

      action.merge('action_params' => rename_values(action['action_params']))
    end
  end

  def rename_values(values)
    return values unless values.is_a?(Array)

    values.map { |value| value == old_label_title ? new_label_title : value }
  end

  def account
    @account ||= Account.find(account_id)
  end
end
