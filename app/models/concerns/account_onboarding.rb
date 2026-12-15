module AccountOnboarding
  extend ActiveSupport::Concern

  REFERRAL_SOURCE_DETAILS_MAX_LENGTH = 500

  ANSWERS_SCHEMA = {
    'type' => %w[object null],
    'properties' => {
      'referral_source_details' => {
        'type' => %w[string null],
        'maxLength' => REFERRAL_SOURCE_DETAILS_MAX_LENGTH
      },
      'onboarding_conversation_management' => {
        'type' => %w[string null],
        'enum' => %w[another_platform direct_channels multiple_tools internal_solution first_setup other] + [nil]
      },
      'onboarding_goal' => {
        'type' => %w[string null],
        'enum' => %w[consolidate respond_faster no_missed_messages automate_with_ai scale_team reduce_costs other] + [nil]
      }
    }
  }.to_json.freeze

  included do
    validates_with JsonSchemaValidator, schema: ANSWERS_SCHEMA, attribute_resolver: ->(record) { record.custom_attributes }
  end

  def onboarding_step
    step = custom_attributes['onboarding_step']
    return nil if step.blank?

    enrichment_key = format(Redis::Alfred::ACCOUNT_ONBOARDING_ENRICHMENT, account_id: id)
    Redis::Alfred.exists?(enrichment_key) ? 'enrichment' : step
  end
end
