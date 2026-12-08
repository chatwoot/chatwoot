class Api::V1::Accounts::Inboxes::SigningKeysController < Api::V1::Accounts::BaseController
  FEATURE = 'signed_identity'.freeze

  before_action :ensure_feature_enabled
  before_action -> { check_authorization(ContactIdentity::SigningKey) }
  before_action :fetch_inbox

  def index
    @signing_keys = @inbox.contact_identity_signing_keys.order(:created_at)
  end

  def create
    @signing_key = @inbox.contact_identity_signing_keys.create!
  end

  def destroy
    @inbox.contact_identity_signing_keys.find(params[:id]).destroy!
    head :ok
  end

  private

  def ensure_feature_enabled
    raise Pundit::NotAuthorizedError unless Current.account.feature_enabled?(FEATURE)
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
  end
end
