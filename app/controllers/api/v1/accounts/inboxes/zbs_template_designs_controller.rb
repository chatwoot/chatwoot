# ZBS templates of one Zalo OA inbox, each built from a Tekomi preset (ZaloOa::Zbs::Preset) and the unit's
# own logo, button targets, bank account or voucher. A draft or a template Zalo rejected can be edited;
# submit sends it to Zalo for review.
class Api::V1::Accounts::Inboxes::ZbsTemplateDesignsController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :fetch_inbox
  before_action :fetch_design, except: [:index, :presets, :create, :upload_image]
  before_action :ensure_editable, only: [:update, :submit]

  rescue_from(ZaloOa::Client::Error) { |error| render_could_not_create_error(error.zbs_description) }

  def index
    render json: ZbsTemplateDesign.where(inbox: @inbox).order(updated_at: :desc).map { |design| design_payload(design) }
  end

  def presets
    render json: ZaloOa::Zbs::Preset::ALL
  end

  def show
    render json: design_payload(@design)
  end

  def create
    attributes = ZaloOa::Zbs::Preset.design_attributes(design_params.require(:preset), unit_values)
    design = ZbsTemplateDesign.create!(attributes.merge(account: Current.account, inbox: @inbox, created_by: Current.user))
    render json: design_payload(design), status: :created
  end

  def update
    @design.update!(ZaloOa::Zbs::Preset.design_attributes(@design.layout['preset'], unit_values))
    render json: design_payload(@design)
  end

  def destroy
    @design.destroy!
    head :no_content
  end

  def submit
    ZaloOa::Zbs::TemplateSubmitService.new(design: @design).perform
    render json: design_payload(@design)
  end

  # Logo and header images must be uploaded to Zalo first; the layout then references the media_id.
  def upload_image
    file = params.require(:file)
    render json: { media_id: ZaloOa::Client.upload_zbs_image(@inbox.channel.valid_access_token, file.tempfile) }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::ZaloOa').find(params[:inbox_id])
  end

  def fetch_design
    @design = ZbsTemplateDesign.find_by!(inbox: @inbox, id: params[:id])
  end

  # Zalo only lets a template be changed while it is a draft here or after Zalo rejected it.
  def ensure_editable
    return if @design.draft? || @design.rejected?

    render_could_not_create_error(I18n.t('errors.zalo_oa.zbs.design_locked'))
  end

  def design_params
    params.require(:zbs_template_design)
  end

  def unit_values
    {
      header: design_params.require(:header).permit(:type, light: [:media_id, :preview], dark: [:media_id, :preview],
                                                            image: [:media_id, :preview]).to_h,
      button_contents: design_params.fetch(:button_contents, []),
      payment: design_params.fetch(:payment, {}).permit(:bank_code, :account_name, :bank_account).to_h,
      voucher: design_params.fetch(:voucher, {}).permit(:name, :condition).to_h
    }
  end

  def design_payload(design)
    design.slice(:id, :name, :template_type, :tag, :layout, :params, :note, :status, :zalo_template_id,
                 :rejection_reason, :preview_url, :submitted_at, :updated_at)
  end
end
