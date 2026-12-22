# GMF group chats of a Zalo OA inbox: the groups the OA manages, the group packages it can use, and
# creating a group with contacts who chat through this OA.
class Api::V1::Accounts::Inboxes::ZaloGroupsController < Api::V1::Accounts::BaseController
  PAGE_SIZE = 50

  before_action :check_admin_authorization?
  before_action :fetch_inbox

  rescue_from(ZaloOa::Client::Error) { |error| render_could_not_create_error("Zalo #{error.code}: #{error.message}".squish) }

  def index
    render json: { groups: fetch_groups }
  end

  def quota
    render json: { packages: ZaloOa::Client.group_quota(zalo_access_token).select { |package| package['status'] == 'available' } }
  end

  # Contacts who chat through this OA one-to-one, the only people whose Zalo user id we know.
  def candidates
    contacts = Current.account.contacts.where(id: zalo_user_contact_inboxes.select(:contact_id))
    contacts = contacts.where('contacts.name ILIKE ?', "%#{params[:q]}%") if params[:q].present?
    render json: { contacts: contacts.order(:name).limit(20).map { |contact| contact.slice(:id, :name, :phone_number) } }
  end

  def create
    group = ZaloOa::Client.create_group(
      zalo_access_token,
      name: params.require(:name),
      description: params[:description],
      asset_id: params.require(:asset_id),
      member_user_ids: member_user_ids
    )
    ZaloOa::GroupContactService.new(inbox: @inbox, group_id: group['group_id']).perform
    render json: group, status: :created
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
  end

  def zalo_access_token
    @zalo_access_token ||= @inbox.channel.valid_access_token
  end

  def fetch_groups
    groups = []
    loop do
      page = ZaloOa::Client.list_groups(zalo_access_token, offset: groups.size, count: PAGE_SIZE) || {}
      groups.concat(Array(page['groups']))
      break if Array(page['groups']).size < PAGE_SIZE || groups.size >= page['total'].to_i
    end
    groups
  end

  # Members are picked among contacts who chat through this OA, so their Zalo user ids are known.
  def member_user_ids
    zalo_user_contact_inboxes.where(contact_id: params.require(:member_contact_ids)).pluck(:source_id)
  end

  def zalo_user_contact_inboxes
    @inbox.contact_inboxes.where.not('source_id LIKE ? OR source_id LIKE ?', 'zbs:%', "#{Conversation::GROUP_THREAD_SOURCE_PREFIX}%")
  end
end
