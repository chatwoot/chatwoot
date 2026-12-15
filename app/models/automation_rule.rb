# == Schema Information
#
# Table name: automation_rules
#
#  id                         :bigint           not null, primary key
#  actions                    :jsonb            not null
#  active                     :boolean          default(TRUE), not null
#  conditions                 :jsonb            not null
#  description                :text
#  event_name                 :string           not null
#  execution_delay            :integer
#  monitor_event_activated_at :datetime
#  name                       :string           not null
#  only_during_business_hours :boolean          default(FALSE), not null
#  created_at                 :datetime         not null
#  updated_at                 :datetime         not null
#  account_id                 :bigint           not null
#  monitor_id                 :bigint
#
# Indexes
#
#  index_automation_rules_on_account_id  (account_id)
#  index_automation_rules_on_monitor_id  (monitor_id)
#
class AutomationRule < ApplicationRecord
  include Rails.application.routes.url_helpers
  include Reauthorizable

  EXECUTION_DELAY_RANGE = (10..43_200) # minutes: 10 min to 30 days
  # Conversation-level delayed rules key their episode on status; only status and attributes
  # that never change after the delay (inbox) are safe to also filter on.
  DELAYED_CONVERSATION_ATTRIBUTES = %w[status inbox_id].freeze

  belongs_to :account
  has_many :pending_executions, class_name: 'AutomationRulePendingExecution', dependent: :delete_all
  has_many_attached :files

  validate :json_conditions_format
  validate :captain_conditions_feature
  validate :captain_conditions_operator
  validate :captain_conditions_description
  validate :json_actions_format
  # Only on action changes, so a rule whose WhatsApp inbox was deleted can still be deactivated or edited.
  validate :whatsapp_template_actions_format, if: :actions_changed?
  validate :query_operator_presence
  validate :query_operator_value
  validates :account_id, presence: true
  validates :execution_delay, numericality: { only_integer: true, in: EXECUTION_DELAY_RANGE }, allow_nil: true
  validate :execution_delay_supported_conditions
  validate :execution_delay_supported_event
  validate :business_hours_supported_event

  after_update_commit :reauthorized!, if: -> { saved_change_to_conditions? }
  # Discard rows armed under the old definition; they re-arm on the next matching event.
  after_update :discard_stale_pending_executions, if: :execution_config_changed?

  scope :active, -> { where(active: true) }

  def conditions_attributes
    %w[content email country_code status message_type browser_language assignee_id team_id referer city company_name inbox_id
       mail_subject phone_number priority conversation_language labels private_note captain_condition]
  end

  def actions_attributes
    %w[send_message add_label remove_label send_email_to_team assign_team assign_agent remove_assigned_agent
       remove_assigned_team send_webhook_event mute_conversation send_attachment change_status resolve_conversation
       open_conversation pending_conversation snooze_conversation change_priority send_email_transcript
       add_private_note send_whatsapp_template].freeze
  end

  def file_base_data
    files.map do |file|
      {
        id: file.id,
        automation_rule_id: id,
        file_type: file.content_type,
        account_id: account_id,
        file_url: url_for(file),
        blob_id: file.blob_id,
        filename: file.filename.to_s
      }
    end
  end

  private

  def json_conditions_format
    return if conditions.blank?

    attributes = conditions.map { |obj, _| obj['attribute_key'] }
    conditions = attributes - conditions_attributes
    conditions -= account.custom_attribute_definitions.pluck(:attribute_key)
    errors.add(:conditions, "Automation conditions #{conditions.join(',')} not supported.") if conditions.any?
  end

  def captain_conditions(rule_conditions = conditions)
    rule_conditions.select { |obj| obj['attribute_key'] == Captain::AutomationConditionService::ATTRIBUTE_KEY }
  end

  def captain_judgments(rule_conditions)
    captain_conditions(rule_conditions).map { |obj| [obj['filter_operator'], obj['values']] }
  end

  # Only adding or changing a Captain condition needs the feature, so a rule saved before the
  # feature was revoked can still be deactivated, edited or cleaned up.
  def captain_conditions_feature
    return if account.feature_enabled?(Captain::AutomationConditionService::FEATURE)

    saved = new_record? ? {} : captain_judgments(conditions_was).tally
    return if captain_judgments(conditions).tally.all? { |judgment, count| count <= saved.fetch(judgment, 0) }

    errors.add(:conditions, 'Captain conditions require the Captain Classifier feature.')
  end

  def captain_conditions_operator
    return if captain_conditions.all? { |obj| Captain::AutomationConditionService::OPERATORS.include?(obj['filter_operator']) }

    errors.add(:conditions, 'Captain conditions support only the detects and does_not_detect operators.')
  end

  def captain_conditions_description
    values = captain_conditions.pluck('values')
    limit = Captain::AutomationConditionService::MAX_DESCRIPTION_LENGTH

    unless values.all? { |value| captain_description?(value) }
      return errors.add(:conditions, 'Captain conditions need exactly one description of what to detect.')
    end
    return if values.all? { |value| value.first.length <= limit }

    errors.add(:conditions, "Captain condition descriptions can have at most #{limit} characters.")
  end

  def captain_description?(value)
    value.is_a?(Array) && value.size == 1 && value.first.is_a?(String) && value.first.present?
  end

  def json_actions_format
    return if actions.blank?

    attributes = actions.map { |obj, _| obj['action_name'] }
    actions = attributes - actions_attributes

    errors.add(:actions, "Automation actions #{actions.join(',')} not supported.") if actions.any?
  end

  def whatsapp_template_actions_format
    template_actions = actions.select { |obj| obj['action_name'] == 'send_whatsapp_template' }
    return if template_actions.all? { |obj| whatsapp_template_params?(obj['action_params']) }

    errors.add(:actions, 'WhatsApp template actions need a WhatsApp inbox, a template and its message.')
  end

  def whatsapp_template_params?(action_params)
    params = action_params.is_a?(Array) && action_params.first
    return false unless params.is_a?(Hash) && params['content'].present? && params['inbox_id'].is_a?(Integer)

    channel = account.inboxes.find_by(id: params['inbox_id'], channel_type: 'Channel::Whatsapp')&.channel
    channel.present? && whatsapp_template_complete?(channel, params['template_params'])
  end

  def whatsapp_template_complete?(channel, template)
    return false unless template.is_a?(Hash)

    processed_params = template['processed_params'] || {}
    approved = approved_whatsapp_template(channel, template)
    processed_params.is_a?(Hash) && approved.present? && whatsapp_template_values_filled?(approved['components'] || [], processed_params)
  end

  # Matches the send path's lookup, so a rule saves only when its template can actually be sent.
  def approved_whatsapp_template(channel, template)
    channel.message_templates.find do |candidate|
      candidate['name'] == template['name'] && candidate['status'].to_s.casecmp?('approved') &&
        candidate['language'].to_s.casecmp?(template['language'].to_s)
    end
  end

  def whatsapp_template_values_filled?(components, processed_params)
    body = components.find { |component| component['type'] == 'BODY' }
    header = components.find { |component| component['type'] == 'HEADER' }
    header_keys = %w[IMAGE VIDEO DOCUMENT].include?(header&.dig('format')) ? %w[media_url media_type] : whatsapp_variables(header)

    whatsapp_values_present?(processed_params['body'], whatsapp_variables(body)) &&
      whatsapp_values_present?(processed_params['header'], header_keys)
  end

  def whatsapp_variables(component)
    component&.dig('text').to_s.scan(/{{([^}]+)}}/).flatten.map(&:strip).uniq
  end

  def whatsapp_values_present?(values, keys)
    return true if keys.empty?

    values.is_a?(Hash) && keys.all? { |key| values[key].present? }
  end

  def query_operator_presence
    return if conditions.blank?

    operators = conditions.select { |obj, _| obj['query_operator'].nil? }
    errors.add(:conditions, 'Automation conditions should have query operator.') if operators.length > 1
  end

  # This validation ensures logical operators are being used correctly in automation conditions.
  # And we don't push any unsanitized query operators to the database.
  def query_operator_value
    conditions.each do |obj|
      validate_single_condition(obj)
    end
  end

  # The fire-time re-check cannot reconstruct changed_attributes, so delayed rules
  # cannot use attribute_changed conditions.
  def execution_delay_supported_conditions
    return if execution_delay.blank? || conditions.blank?
    return if conditions.none? { |obj| obj['filter_operator'] == 'attribute_changed' }

    errors.add(:execution_delay, 'cannot be used with attribute_changed conditions.')
  end

  # Conversation-level episodes key on status_changed_at alone. Mutable attributes would collapse
  # distinct periods into one episode, so only status and immutable filters (inbox) are allowed.
  def execution_delay_supported_event
    return if execution_delay.blank? || conditions.blank? || event_name == 'message_created'
    return if conditions.all? { |obj| DELAYED_CONVERSATION_ATTRIBUTES.include?(obj['attribute_key']) }

    errors.add(:execution_delay, 'only supports status and inbox conditions for conversation-level events.')
  end

  # Monitor matches are delivered by their own job, which doesn't check business hours.
  def business_hours_supported_event
    return unless only_during_business_hours? && event_name == 'monitor_matched'

    errors.add(:only_during_business_hours, 'is not supported for monitor events.')
  end

  # Deactivating counts: without it a rule turned off and back on before its due time would still
  # run the actions the admin turned it off to stop.
  def execution_config_changed?
    saved_change_to_active? || saved_change_to_execution_delay? || saved_change_to_only_during_business_hours? ||
      saved_change_to_event_name? || saved_change_to_conditions? || saved_change_to_actions?
  end

  def discard_stale_pending_executions
    # armed = pending + processing, the rows the sweep would otherwise still run. Rows already
    # executing are left alone: their actions are in flight and cannot be called back.
    pending_executions.armed.delete_all
  end

  def validate_single_condition(condition)
    query_operator = condition['query_operator']

    return if query_operator.nil?
    return if query_operator.empty?

    operator = query_operator.upcase
    errors.add(:conditions, 'Query operator must be either "AND" or "OR"') unless %w[AND OR].include?(operator)
  end
end

AutomationRule.include_mod_with('Audit::AutomationRule')
AutomationRule.prepend_mod_with('AutomationRule')
