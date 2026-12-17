require 'rails_helper'

RSpec.describe 'Notes API', type: :request do
  let!(:account) { create(:account) }
  let!(:contact) { create(:contact, account: account) }
  let!(:note) { create(:note, contact: contact) }
  let!(:agent) { create(:user, account: account, role: :agent) }

  describe 'GET /api/v1/accounts/{account.id}/contacts/{contact.id}/notes' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'returns all notes to agents' do
        get "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        body = JSON.parse(response.body, symbolize_names: true)
        expect(body.first[:content]).to eq(note.content)
      end

      it 'returns the pinned state of each note' do
        note.update!(pinned: true)

        get "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes",
            headers: agent.create_new_auth_token,
            as: :json

        expect(JSON.parse(response.body, symbolize_names: true).first[:pinned]).to be(true)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/contacts/{contact.id}/notes/{note.id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the note for agents' do
        get "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(JSON.parse(response.body, symbolize_names: true)[:id]).to eq(note.id)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/contacts/{contact.id}/notes' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes",
             params: { content: 'test message' },
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'creates a new note' do
        post "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes",
             params: { content: 'test note' },
             headers: agent.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(JSON.parse(response.body, symbolize_names: true)[:content]).to eq('test note')
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/contacts/{contact.id}/notes/:id' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
              params: { content: 'test message' },
              as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'updates the note' do
        patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
              params: { content: 'test message' },
              headers: agent.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:success)
        expect(JSON.parse(response.body, symbolize_names: true)[:content]).to eq('test message')
      end

      it 'pins the note' do
        patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
              params: { pinned: true },
              headers: agent.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:success)
        expect(JSON.parse(response.body, symbolize_names: true)[:pinned]).to be(true)
        expect(note.reload.pinned).to be(true)
      end

      it 'keeps the note author when another agent pins it' do
        author = note.user

        patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
              params: { pinned: true },
              headers: agent.create_new_auth_token,
              as: :json

        expect(note.reload.user).to eq(author)
      end

      it 'returns unprocessable entity when the contact already has three pinned notes' do
        create_list(:note, 3, contact: contact, pinned: true)

        patch "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
              params: { pinned: true },
              headers: agent.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body, symbolize_names: true)[:message]).to eq('A contact can have up to 3 pinned notes')
        expect(note.reload.pinned).to be(false)
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/notes/:id' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'delete note if agent' do
        delete "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/notes/#{note.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Note.exists?(note.id)).to be false
      end
    end
  end
end
