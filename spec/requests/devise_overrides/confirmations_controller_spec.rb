require 'rails_helper'

RSpec.describe 'Confirmations API', type: :request do
  describe 'POST /auth/confirmation' do
    let(:account) { create(:account) }
    let(:user) { create(:user, account: account, skip_confirmation: false) }

    def confirm_user(user)
      post user_confirmation_path,
           params: { confirmation_token: user.confirmation_token },
           as: :json
    end

    it 'issues session tokens on successful confirmation' do
      account.enable_features!(:api_and_webhooks)
      confirm_user(user)

      expect(response).to have_http_status(:success)
      expect(response.headers['access-token']).to be_present
      expect(user.reload.confirmed?).to be true
      expect(response.parsed_body.fetch('data')).to include(
        'access_token' => user.access_token.token,
        'pubsub_token' => user.pubsub_token
      )
      expect(Current.user).to be_nil
    end

    context 'when a confirmed user changes their email' do
      let(:user) { create(:user, account: account, email: 'current@example.com') }
      let(:new_email) { 'new@example.com' }

      it 'keeps the current email until the new address is confirmed' do
        user.update!(email: new_email)

        expect(user.reload).to have_attributes(email: 'current@example.com', unconfirmed_email: new_email)
        expect(user.confirmation_token).to be_present

        confirm_user(user)

        expect(response).to have_http_status(:success)
        expect(user.reload).to have_attributes(email: new_email, unconfirmed_email: nil)
      end

      it 'keeps the latest confirmation token paired with its address across competing changes' do
        user.update!(email: new_email)
        competing_request = User.find(user.id)
        competing_request.update!(email: 'other@example.com')
        user.update!(email: new_email)

        confirm_user(competing_request)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.headers['access-token']).to be_nil
        expect(user.reload).to have_attributes(email: 'current@example.com', unconfirmed_email: new_email)

        confirm_user(user)

        expect(response).to have_http_status(:success)
        expect(user.reload).to have_attributes(email: new_email, unconfirmed_email: nil)
      end
    end

    context 'when account enforces MFA' do
      before do
        skip('Skipping since MFA is not configured in this environment') unless Chatwoot.encryption_configured?
        account.update!(enforce_mfa: true)
      end

      it 'confirms the user but withholds session tokens' do
        confirm_user(user)

        expect(response).to have_http_status(:success)
        expect(response.headers['access-token']).to be_nil
        expect(response.parsed_body['redirect_url']).to eq('/app/login')
        expect(user.reload.confirmed?).to be true
      end
    end

    context 'when the user is already enrolled in MFA' do
      before do
        skip('Skipping since MFA is not configured in this environment') unless Chatwoot.encryption_configured?
        user.enable_two_factor!
        user.update!(otp_required_for_login: true)
      end

      it 'confirms the user but withholds session tokens' do
        confirm_user(user)

        expect(response).to have_http_status(:success)
        expect(response.headers['access-token']).to be_nil
        expect(response.parsed_body['redirect_url']).to eq('/app/login')
        expect(user.reload.confirmed?).to be true
      end
    end
  end
end
