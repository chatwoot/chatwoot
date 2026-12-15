require 'rails_helper'

RSpec.describe 'Super Admin accounts API', type: :request do
  include ActiveJob::TestHelper

  let!(:super_admin) { create(:super_admin) }
  let!(:account) { create(:account) }

  describe 'GET /super_admin/accounts' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get '/super_admin/accounts'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/accounts'
        expect(response).to have_http_status(:success)
        expect(response.body).to include('New account')
        expect(response.body).to include(account.name)
      end
    end
  end

  describe 'GET /super_admin/accounts/{account_id}' do
    context 'when it is an authenticated user' do
      it 'shows effective Captain model routing', if: ChatwootApp.enterprise? do
        account.update!(captain_models: { 'editor' => 'gpt-5.1', 'conversation_completion' => 'gpt-5.2' })
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}"
        document = Nokogiri::HTML(response.body)
        summaries = document.css('details summary').map { |summary| summary.text.squish }
        routing_panel = document.at_css('#captain_models').parent.at_css('details')
        completion_card = routing_panel.css('.rounded-md').find { |card| card.text.include?('conversation_completion') }

        expect(response).to have_http_status(:success)
        expect(document.at_css('#captain_models').text.squish).to eq('Captain models')
        expect(summaries).to include('View model routing')
        expect(summaries).not_to include('All features', 'Captain models')
        expect(routing_panel.text.squish).to include('Customer features', 'Internal features')
        expect(completion_card.text.squish).to include('Inactive conversation completion evaluator', 'GPT-5.2', 'Account override')
        expect(response.body).to include('Editor', 'OpenAI', 'openai', 'gpt-5.1', 'Help center query translation', 'Default')
      end

      it 'shows the reasoning effort each feature runs at', if: ChatwootApp.enterprise? do
        account.update!(captain_reasoning_efforts: { 'editor' => 'low' })
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}"
        cards = Nokogiri::HTML(response.body).at_css('#captain_models').parent.at_css('details').css('.rounded-md')
        effort_of = lambda do |feature_key|
          cards.find { |card| card.text.include?(feature_key) }.text.squish[/Reasoning effort: \w+( · Account override)?/]
        end

        expect(effort_of.call('editor')).to eq('Reasoning effort: Low · Account override')
        expect(effort_of.call('copilot_workflows')).to eq('Reasoning effort: Off')
        expect(effort_of.call('conversation_faq_generation')).to be_nil
      end
    end
  end

  describe 'GET /super_admin/accounts/{account_id}/edit' do
    context 'when it is an authenticated user' do
      it 'renders separate Captain model selectors for customer and internal AI features', if: ChatwootApp.enterprise? do
        account.update!(captain_models: { 'editor' => 'gpt-5.1' })
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"

        expect(response).to have_http_status(:success)
        (Llm::Models.feature_keys + Llm::Models.internal_feature_keys).each do |feature_key|
          expect(response.body).to include("account[captain_models][#{feature_key}]")
        end

        document = Nokogiri::HTML(response.body)
        editor_input = document.at_css('input[name="account[captain_models][editor]"]')
        completion_input = document.at_css('input[name="account[captain_models][conversation_completion]"]')

        expect(response.body).to include('Customer features', 'Internal features')
        expect(editor_input.to_h).to include('value' => 'gpt-5.1', 'aria-controls' => 'captain-model-options')
        expect(completion_input['placeholder']).to eq('Use default')
        expect(document.css('#captain-model-options [data-model-option]').pluck('data-model-option'))
          .to include(*Llm::Models.models_for('conversation_completion'))
      end

      it 'renders a reasoning effort selector for each feature that can leave OpenAI', if: ChatwootApp.enterprise? do
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"
        document = Nokogiri::HTML(response.body)
        editor_select = document.at_css('select[name="account[captain_reasoning_efforts][editor]"]')

        expect(editor_select.css('option').map(&:text)).to eq(['Reasoning effort: default', 'Off', 'Low', 'Medium', 'High'])
        expect(editor_select.at_css('option[selected]')).to be_nil
        expect(document.at_css('select[name="account[captain_reasoning_efforts][audio_transcription]"]')).to be_nil
      end

      it 'flags a saved model the registry no longer lists', if: ChatwootApp.enterprise? do
        account.update!(captain_models: { 'editor' => 'anthropic:claude-haiku-5-5' }, captain_reasoning_efforts: { 'editor' => 'low' })
        allow(Llm::Registry).to receive(:find).and_call_original
        allow(Llm::Registry).to receive(:find).with('anthropic:claude-haiku-5-5').and_return(nil)
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"
        document = Nokogiri::HTML(response.body)
        editor_card = document.at_css('input[name="account[captain_models][editor]"]').ancestors('.rounded-md').first

        expect(editor_card.text).to include('This model is no longer available, so the default is used.')
        expect(editor_card.at_css('select option[selected]')['value']).to eq('low')
      end

      it 'scopes OpenAI-only account inputs to their models and warns when a saved reasoning effort is not sent', if: ChatwootApp.enterprise? do
        account.update!(
          captain_models: { 'editor' => 'anthropic:claude-haiku-5-5' },
          captain_reasoning_efforts: { 'editor' => 'none' }
        )
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"
        document = Nokogiri::HTML(response.body)
        audio_input = document.at_css('input[name="account[captain_models][audio_transcription]"]')
        editor_card = document.at_css('input[name="account[captain_models][editor]"]').ancestors('.rounded-md').first

        expect(document.css('#captain-model-options [data-model-option]').pluck('data-model-option')).to include('gpt-transcribe')
        expect(audio_input['data-listed-models']).to eq('gpt-transcribe')
        expect(audio_input['data-allow-registry']).to eq('false')
        expect(editor_card.text).to include('This effort is not sent to Claude Haiku 5.5, which runs at its own default.')
      end

      it 'leaves Calls on mobile out of the feature list', if: ChatwootApp.enterprise? do
        sign_in(super_admin, scope: :super_admin)

        get "/super_admin/accounts/#{account.id}/edit"

        expect(response.body).to include('enabled_features[feature_channel_voice]')
        expect(response.body).not_to include('enabled_features[feature_mobile_voice_push]')
      end
    end
  end

  describe 'PATCH /super_admin/accounts/{account_id}' do
    context 'when it is an authenticated user' do
      it 'updates Captain model overrides without changing unrelated settings' do
        account.update!(
          captain_models: { 'editor' => 'gpt-5.1' },
          keep_pending_on_bot_failure: true
        )
        sign_in(super_admin, scope: :super_admin)

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    editor: '',
                    assistant: 'gpt-5.2',
                    conversation_completion: 'gpt-5.2'
                  },
                  captain_reasoning_efforts: { editor: '', assistant: 'low' }
                }
              }

        expect(response).to have_http_status(:redirect)
        expect(account.reload.captain_models).to eq(
          'assistant' => 'gpt-5.2',
          'conversation_completion' => 'gpt-5.2'
        )
        expect(account.captain_reasoning_efforts).to eq('assistant' => 'low')
        expect(account.keep_pending_on_bot_failure).to be true
      end

      context 'with a hidden feature' do
        before { sign_in(super_admin, scope: :super_admin) }

        def update_with_voice_channel
          patch "/super_admin/accounts/#{account.id}",
                params: {
                  account: { name: account.name, locale: account.locale, status: account.status },
                  enabled_features: { feature_channel_voice: true }
                }
        end

        it 'keeps Calls on mobile on when the form is saved' do
          account.enable_features!('mobile_voice_push')

          update_with_voice_channel

          expect(account.reload.feature_enabled?('channel_voice')).to be true
          expect(account.feature_enabled?('mobile_voice_push')).to be true
        end

        it 'keeps Calls on mobile off when the form is saved' do
          account.disable_features!('mobile_voice_push')

          update_with_voice_channel

          expect(account.reload.feature_enabled?('mobile_voice_push')).to be false
        end
      end

      it 'rejects invalid Captain model overrides' do
        sign_in(super_admin, scope: :super_admin)
        existing_captain_models = account.captain_models

        patch "/super_admin/accounts/#{account.id}",
              params: {
                account: {
                  name: account.name,
                  locale: account.locale,
                  status: account.status,
                  captain_models: {
                    help_center_query_translation: 'gpt-5.1'
                  }
                }
              }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include('not a valid model for help_center_query_translation')
        expect(account.reload.captain_models).to eq(existing_captain_models)
      end
    end
  end

  describe 'POST /super_admin/accounts/{account_id}/reset_cache' do
    before do
      create(:label, account: account)
      create(:inbox, account: account)
      create(:team, account: account)
    end

    after do
      Conversations::UnreadCounts::Store.clear_account!(account.id)
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'shows the list of accounts' do
        expect(account.cache_keys.keys).to contain_exactly(:inbox, :label, :team, :canned_response)
        sign_in(super_admin, scope: :super_admin)

        now_timestamp = Time.now.utc.to_i
        post "/super_admin/accounts/#{account.id}/reset_cache"
        expect(response).to have_http_status(:redirect)
        expect(flash[:notice]).to eq('Cache keys cleared')

        range = now_timestamp..(now_timestamp + 10)
        expect(account.reload.cache_keys.values.all? { |v| range.cover?(v.to_i) }).to be(true)
      end

      it 'clears conversation unread count cache' do
        inbox = account.inboxes.first
        store = Conversations::UnreadCounts::Store
        inbox_key = store.inbox_key(account.id, inbox.id)
        store.mark_base_ready!(account.id)
        store.add_base_membership(account_id: account.id, inbox_id: inbox.id, label_ids: [], conversation_id: 1)

        sign_in(super_admin, scope: :super_admin)
        post "/super_admin/accounts/#{account.id}/reset_cache"

        expect(response).to have_http_status(:redirect)
        expect(store.base_ready?(account.id)).to be(false)
        expect(store.counts_for_keys([inbox_key])).to eq(inbox_key => 0)
      end
    end
  end

  describe 'DELETE /super_admin/accounts/{account_id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/super_admin/accounts/#{account.id}"
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated user' do
      it 'Deletes the account' do
        total_accounts = Account.count
        sign_in(super_admin, scope: :super_admin)

        perform_enqueued_jobs(only: DeleteObjectJob) do
          delete "/super_admin/accounts/#{account.id}"
        end

        expect(Account.count).to eq(total_accounts - 1)
      end
    end
  end
end
