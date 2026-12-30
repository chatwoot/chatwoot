class DataExports::CreationService
  def initialize(account:, initiated_by:, options:, type: 'contacts')
    @account = account
    @initiated_by = initiated_by
    @options = options
    @type = type
  end

  def perform(replacing: nil)
    options = case @type
              when 'contacts' then contact_options
              when 'conversations' then DataExports::Conversations::Options.new(account: @account, options: @options).validate!.stored_options
              else raise DataExports::InvalidOptions, 'Unsupported export type.'
              end
    export = DataExports::Admission.new(@account).create!(requester: @initiated_by, type: @type, options: options, replacing: replacing)
    self.class.enqueue(export)
  end

  def self.enqueue(export)
    job = export.data_type == 'contacts' ? DataExports::ContactsJob : DataExports::ConversationsJob
    run_id = export.active_run_id
    ActiveRecord.after_all_transactions_commit { job.perform_later(export, run_id) }
    export
  end

  private

  def contact_options
    selection = DataExports::ContactSelection.new(account: @account, user: @initiated_by, options: @options).validate!
    selection.options.merge(column_names: selection.columns.uniq)
  end
end
