require 'rails_helper'

RSpec.describe 'Auth registration routes', type: :request do
  let(:user) { create(:user, password: 'Password1!') }

  it 'does not route account updates' do
    put '/auth', params: { password: 'Changed1!', password_confirmation: 'Changed1!', email: 'changed@example.com' },
                 headers: user.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(user.reload.email).not_to eq('changed@example.com')
    expect(user.valid_password?('Password1!')).to be true
  end

  it 'does not route account deletion' do
    delete '/auth', headers: user.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
    expect(User.exists?(user.id)).to be true
  end

  it 'does not route sign ups' do
    expect do
      post '/auth', params: { email: 'new@example.com', password: 'Password1!', password_confirmation: 'Password1!' }, as: :json
    end.not_to change(User, :count)

    expect(response).to have_http_status(:not_found)
  end
end
