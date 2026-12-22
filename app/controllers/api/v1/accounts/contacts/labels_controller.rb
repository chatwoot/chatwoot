class Api::V1::Accounts::Contacts::LabelsController < Api::V1::Accounts::Contacts::BaseController
  include LabelConcern

  # Labels an agent sets on a contact are mirrored to the contact's Zalo OA follower tags.
  def create
    previous = @contact.label_list.dup
    super
    added = @labels - previous
    removed = previous - @labels
    ZaloOa::TagSyncJob.perform_later(@contact, added, removed) if added.any? || removed.any?
  end

  private

  def model
    @model ||= @contact
  end

  def permitted_params
    params.permit(labels: [])
  end
end
