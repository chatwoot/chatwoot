class DataImports::Csv::ContactWriter
  STANDARD_FIELDS = %w[name email identifier phone_number].freeze
  DIAGNOSTIC_FIELDS = %w[errors].freeze

  def initialize(account, fields)
    @account = account
    @fields = fields.except(*DIAGNOSTIC_FIELDS)
    @fields['email'] = @fields['email'].strip.downcase if @fields['email'].present?
    phone = @fields['phone_number']&.strip&.delete_prefix("'")
    @fields['phone_number'] = phone.start_with?('+') ? phone : "+#{phone}" if phone.present?
  end

  def perform
    labels = validated_labels
    contact = matched_contact || @account.contacts.new
    outcome = contact.new_record? ? 'created' : 'updated'
    assign_fields(contact)
    mark_imported_contact_as_lead(contact)
    raise ActiveRecord::RecordInvalid, contact unless contact.valid?

    Contacts::SyncAttributes.new(contact).perform
    contact = persist(contact)
    apply_labels(contact, labels)
    [contact, outcome]
  end

  private

  # A CSV row is an explicit contact record supplied by the account, not an
  # anonymous website visitor. Without this, name-only rows stay visitors and
  # disappear from contact lists that resolve leads only (crm_v2).
  # A row with no name, email, identifier or phone identifies nobody, so it is
  # left as a visitor instead of promoting a blank contact into the lead list.
  def mark_imported_contact_as_lead(contact)
    return unless contact.new_record?
    return if @fields.values_at(*STANDARD_FIELDS).all?(&:blank?)

    contact.contact_type = 'lead'
  end

  def matched_contact
    contacts = %w[identifier email phone_number].filter_map do |field|
      next if @fields[field].blank?

      @account.contacts.lock.find_by(field => @fields[field])
    end.uniq(&:id)
    raise CustomExceptions::DataImport::InvalidCsvError, 'The identifiers match different contacts.' if contacts.size > 1

    contacts.first
  end

  def assign_fields(contact)
    contact.assign_attributes(@fields.slice(*STANDARD_FIELDS).compact_blank)
    contact.additional_attributes = contact.additional_attributes.to_h.merge(@fields.slice('company_name', 'city').compact_blank)
    contact.custom_attributes = contact.custom_attributes.to_h.merge(@fields.except(*STANDARD_FIELDS, 'labels').compact_blank)
    contact.updated_at = Time.current
    contact.created_at ||= Time.current
  end

  def persist(contact)
    # Validation and normalization happen above; suppress normal contact callbacks during imports.
    # rubocop:disable Rails/SkipsModelValidations
    if contact.new_record?
      result = Contact.insert_all!([contact.attributes.slice(*Contact.column_names).except('id')], returning: %w[id])
      @account.contacts.find(result.rows.first.first)
    else
      contact.update_columns(contact.changes.slice(*Contact.column_names).transform_values(&:last))
      contact
    end
    # rubocop:enable Rails/SkipsModelValidations
  end

  def validated_labels
    labels = @fields['labels'].to_s.split(',').map { |label| label.strip.downcase }.reject(&:blank?).uniq
    unknown = labels - @account.labels.where(title: labels).pluck(:title)
    raise CustomExceptions::DataImport::InvalidCsvError, "Unknown labels: #{unknown.join(', ')}" if unknown.any?

    labels
  end

  def apply_labels(contact, labels)
    return if labels.empty?

    tags = ActsAsTaggableOn::Tag.find_or_create_all_with_like_by_name(labels)
    tag_ids = tags.map(&:id) - contact.taggings.where(context: 'labels').pluck(:tag_id)
    taggings = tag_ids.map do |tag_id|
      { tag_id: tag_id, taggable_type: 'Contact', taggable_id: contact.id, context: 'labels', created_at: Time.current }
    end
    ActsAsTaggableOn::Tagging.insert_all(taggings) # rubocop:disable Rails/SkipsModelValidations
  end
end
