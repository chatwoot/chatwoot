class AccountBlobFinder
  def initialize(account)
    @account = account
  end

  def find_signed(signed_id)
    blob = ActiveStorage::Blob.find_signed(signed_id.to_s)
    blob if blob.present? && accessible?(blob)
  end

  def accessible?(blob)
    blob.attachments.distinct.pluck(:record_type).none? do |record_type|
      attached_outside_account?(blob, record_type)
    end
  end

  private

  def attached_outside_account?(blob, record_type)
    model = record_type.safe_constantize
    return true unless model&.column_names&.include?('account_id')

    model.where(id: blob.attachments.where(record_type: record_type).select(:record_id))
         .where(model.arel_table[:account_id].is_distinct_from(@account&.id))
         .exists?
  end
end
