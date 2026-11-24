class AccountBlobFinder
  def initialize(account)
    @account = account
  end

  def find_signed(signed_id)
    blob = ActiveStorage::Blob.find_signed(signed_id.to_s)
    blob if blob.present? && accessible?(blob)
  end

  def accessible?(blob)
    blob.attachments.includes(:record).all? { |attachment| attachment.record.try(:account_id) == @account&.id }
  end
end
