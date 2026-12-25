require 'csv'

## Finds and removes Perfex data that the old installation-wide sync copied into accounts that
## never connected that CRM. Run through `rake perfex:leaked_data` (report) and
## `rake perfex:cleanup_leaked_data APPLY=1` (changes data); see lib/tasks/perfex.rake.
##
## Per affected account:
## - sync_created: contacts the sync created (name equals the CRM name, no channel identity,
##   conversation or note in this account). Deleted.
## - linked: any other contact carrying Perfex ids, i.e. a real contact of this account that got
##   matched to the foreign CRM. Kept; Perfex ids, CRM metadata and the Perfex company are removed.
## - crm_marked: contacts with only the CRM "match failed" marker. Kept; the marker is removed.
## - companies: companies carrying a Perfex customer id. Deleted once no contact uses them,
##   otherwise kept without the Perfex id.
class Crm::Perfex::LeakedDataCleanupService
  CONTACT_LINKED = "contacts.additional_attributes -> 'external' ->> 'perfex_contact_id' IS NOT NULL".freeze
  CONTACT_CRM_MARKED = "contacts.additional_attributes ? 'crm'".freeze
  COMPANY_LINKED = "companies.additional_attributes -> 'external' ->> 'perfex_customer_id' IS NOT NULL".freeze
  SYNC_CREATED_NAME = <<~SQL.squish.freeze
    (COALESCE(contacts.additional_attributes -> 'crm' ->> 'name', '') <> ''
      AND contacts.name = contacts.additional_attributes -> 'crm' ->> 'name')
    OR (COALESCE(contacts.additional_attributes -> 'crm' ->> 'name', '') = ''
      AND contacts.name IN (COALESCE(contacts.email, ''), COALESCE(contacts.phone_number, ''),
                            'Perfex ' || (contacts.additional_attributes -> 'external' ->> 'perfex_contact_id')))
  SQL
  NO_ACTIVITY = <<~SQL.squish.freeze
    NOT EXISTS (SELECT 1 FROM contact_inboxes WHERE contact_inboxes.contact_id = contacts.id)
    AND NOT EXISTS (SELECT 1 FROM conversations WHERE conversations.contact_id = contacts.id)
    AND NOT EXISTS (SELECT 1 FROM notes WHERE notes.contact_id = contacts.id)
  SQL

  pattr_initialize [:account!]

  # Reports every affected account (every account except those that connected their own Perfex
  # CRM), writes one CSV row per record and, with apply: true, cleans each account.
  def self.run(csv_path:, apply: false, only_ids: nil, out: $stdout)
    owners = Integrations::Hook.where(app_id: Crm::Perfex::Config::APP_ID).select(:account_id)
    accounts = Account.where.not(id: owners)
    accounts = accounts.where(id: only_ids) if only_ids.present?

    CSV.open(csv_path, 'w') do |csv|
      csv << %w[account_id type id name category action]
      accounts.find_each { |account| new(account: account).export(csv, out, apply: apply) }
    end
  end

  def export(csv, out, apply:)
    counts = report
    return if counts.except(:conversations_with_crm_tickets).values.all?(&:zero?)

    out.puts "Account #{account.id} (#{account.name}): #{counts.map { |key, value| "#{key}=#{value}" }.join(' ')}"
    rows.each { |row| csv << row.values }
    apply! if apply
  end

  def report
    {
      sync_created: sync_created_contacts.count,
      linked: linked_contacts.count,
      crm_marked: crm_marked_contacts.count,
      companies: perfex_companies.count,
      conversations_with_crm_tickets: account.conversations.where("custom_attributes ?| array['crm_tickets', 'crm_ticket']").count
    }
  end

  def rows
    sync_created_contacts.map { |contact| row('contact', contact, 'sync_created', 'delete') } +
      linked_contacts.map { |contact| row('contact', contact, 'linked', 'unlink') } +
      crm_marked_contacts.map { |contact| row('contact', contact, 'crm_marked', 'strip_crm_marker') } +
      perfex_companies.map { |company| row('company', company, 'perfex_company', 'delete_if_unused') }
  end

  def apply!
    sync_created_contacts.find_each(&:destroy!)
    perfex_company_ids = perfex_companies.ids
    linked_contacts.find_each { |contact| unlink_contact(contact, perfex_company_ids) }
    crm_marked_contacts.find_each { |contact| unlink_contact(contact, perfex_company_ids) }
    perfex_companies.find_each do |company|
      Company.reset_counters(company.id, :contacts)
      company.reload.contacts_count.zero? ? company.destroy! : unlink_company(company)
    end
    Redis::Alfred.delete(format(Crm::Perfex::SyncContactsJob::WATERMARK_KEY, account_id: account.id))
  end

  private

  def linked_scope
    account.contacts.where(CONTACT_LINKED)
  end

  def sync_created_contacts
    linked_scope.where(SYNC_CREATED_NAME).where(NO_ACTIVITY)
  end

  def linked_contacts
    linked_scope.where.not(id: sync_created_contacts.select(:id))
  end

  def crm_marked_contacts
    account.contacts.where.not(CONTACT_LINKED).where(CONTACT_CRM_MARKED)
  end

  def perfex_companies
    account.companies.where(COMPANY_LINKED)
  end

  # Written with update_columns so thousands of clean-ups don't fire contact_updated webhooks,
  # validations on legacy data or auto-merge; company counters are reset in apply!.
  def unlink_contact(contact, perfex_company_ids)
    attributes = contact.additional_attributes.except('crm')
    external = (attributes['external'] || {}).except('perfex_contact_id', 'perfex_customer_id')
    external.present? ? attributes['external'] = external : attributes.delete('external')

    updates = { additional_attributes: attributes, updated_at: Time.current }
    if perfex_company_ids.include?(contact.company_id)
      attributes.delete('company_name')
      updates[:company_id] = nil
    end
    contact.update_columns(updates) # rubocop:disable Rails/SkipsModelValidations
  end

  def unlink_company(company)
    attributes = company.additional_attributes
    external = (attributes['external'] || {}).except('perfex_customer_id')
    external.present? ? attributes['external'] = external : attributes.delete('external')
    company.update!(additional_attributes: attributes)
  end

  def row(type, record, category, action)
    { account_id: account.id, type: type, id: record.id, name: record.name, category: category, action: action }
  end
end
