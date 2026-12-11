require 'rails_helper'

describe Whatsapp::Providers::WhatsappCloudService do
  subject(:service) { described_class.new(whatsapp_channel: whatsapp_channel) }

  let(:conversation) { create(:conversation, inbox: whatsapp_channel.inbox) }
  let(:business_management_token) { nil }
  let(:whatsapp_channel) do
    create(
      :channel_whatsapp,
      provider: 'whatsapp_cloud',
      business_management_token: business_management_token,
      validate_provider_config: false,
      sync_templates: false
    )
  end

  let(:message) do
    create(:message, conversation: conversation, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox, source_id: 'external_id')
  end

  let(:message_with_reply) do
    create(:message, conversation: conversation, message_type: :outgoing, content: 'reply', inbox: whatsapp_channel.inbox,
                     content_attributes: { in_reply_to: message.id })
  end

  let(:response_headers) { { 'Content-Type' => 'application/json' } }
  let(:whatsapp_response) { { messages: [{ id: 'message_id' }] } }
  let(:media_upload_url) { 'https://graph.facebook.com/v22.0/123456789/media' }

  before do
    stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates?access_token=test_key')
    stub_request(:post, media_upload_url)
      .to_return(status: 200, body: { id: 'uploaded_media_id' }.to_json, headers: response_headers)
  end

  describe '#send_message' do
    context 'when called' do
      it 'calls message endpoints for normal messages' do
        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp',
              context: nil,
              to: '+123456789',
              text: { body: message.content },
              type: 'text'
            }.to_json
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'preserves HTML-like content in normal message requests' do
        message.update!(content: "<a>\n<b></b></a>asdf")

        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp',
              context: nil,
              to: '+123456789',
              text: { body: message.content },
              type: 'text'
            }.to_json
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints for a reply to messages' do
        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp',
              context: {
                message_id: message.source_id
              },
              to: '+123456789',
              text: { body: message_with_reply.content },
              type: 'text'
            }.to_json
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message_with_reply)).to eq 'message_id'
      end

      it 'calls message endpoints for image attachment message messages' do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
        attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        attachment.save!

        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: hash_including({
                                   messaging_product: 'whatsapp',
                                   to: '+123456789',
                                   type: 'image',
                                   image: WebMock::API.hash_including({ caption: message.content, id: 'uploaded_media_id' })
                                 })
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints for document attachment message messages' do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :file)
        attachment.file.attach(io: Rails.root.join('spec/assets/sample.pdf').open, filename: 'sample.pdf', content_type: 'application/pdf')
        attachment.save!

        # ref: https://github.com/bblimke/webmock/issues/900
        # reason for Webmock::API.hash_including
        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: hash_including({
                                   messaging_product: 'whatsapp',
                                   to: '+123456789',
                                   type: 'document',
                                   document: WebMock::API.hash_including({ filename: 'sample.pdf', caption: message.content,
                                                                           id: 'uploaded_media_id' })
                                 })
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints for audio voice message with voice flag' do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :audio, meta: { 'is_voice_message' => true })
        attachment.file.attach(io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'voice.ogg', content_type: 'audio/ogg')
        attachment.save!

        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: hash_including({
                                   messaging_product: 'whatsapp',
                                   to: '+123456789',
                                   type: 'audio',
                                   audio: WebMock::API.hash_including({ id: 'uploaded_media_id', voice: true })
                                 })
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints for regular audio attachment without voice flag' do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :audio)
        attachment.file.attach(io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'audio.ogg', content_type: 'audio/ogg')
        attachment.save!

        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: hash_including({
                                   messaging_product: 'whatsapp',
                                   to: '+123456789',
                                   type: 'audio'
                                 })
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

        result = service.send_message('+123456789', message)
        expect(result).to eq 'message_id'
      end
    end

    context 'when the media upload fails' do
      it 'falls back to sending the download url' do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
        attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
        attachment.save!

        stub_request(:post, media_upload_url).to_return(status: 429, body: {}.to_json, headers: response_headers)
        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(body: hash_including({ image: WebMock::API.hash_including({ link: anything }) }))
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end
    end
  end

  describe '#send_interactive message' do
    context 'when called' do
      it 'calls message endpoints with button payload when number of items is less than or equal to 3' do
        message = create(:message, message_type: :outgoing, content: 'test',
                                   inbox: whatsapp_channel.inbox, content_type: 'input_select',
                                   content_attributes: {
                                     items: [
                                       { title: 'Burito', value: 'Burito' },
                                       { title: 'Pasta', value: 'Pasta' },
                                       { title: 'Sushi', value: 'Sushi' }
                                     ]
                                   })
        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: nil, to: '+123456789',
              interactive: {
                type: 'button',
                body: {
                  text: 'test'
                },
                action: '{"buttons":[{"type":"reply","reply":{"id":"Burito","title":"Burito"}},{"type":"reply",' \
                        '"reply":{"id":"Pasta","title":"Pasta"}},{"type":"reply","reply":{"id":"Sushi","title":"Sushi"}}]}'
              }, type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints with list payload when descriptions are present' do
        items = [
          { title: 'Burito', value: 'Burito', description: 'A tortilla wrap with fillings' },
          { title: 'Pasta', value: 'Pasta', description: 'An Italian noodle dish' },
          { title: 'Sushi', value: 'Sushi', description: 'Rice and seafood rolls' }
        ]
        message = create(:message, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                   content_type: 'input_select', content_attributes: { items: items })

        expected_action = {
          button: I18n.t('conversations.messages.whatsapp.list_button_label'),
          sections: [
            {
              rows: items.map do |item|
                { id: item[:value], title: item[:title], description: item[:description] }
              end
            }
          ]
        }.to_json

        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: nil, to: '+123456789',
              interactive: {
                type: 'list',
                body: {
                  text: 'test'
                },
                action: expected_action
              },
              type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints with list payload when number of items is greater than 3' do
        items = [
          { title: 'Burito', value: 'Burito', description: 'A tortilla wrap with fillings' },
          { title: 'Pasta', value: 'Pasta', description: 'An Italian noodle dish' },
          { title: 'Sushi', value: 'Sushi', description: 'Rice and seafood rolls' },
          { title: 'Salad', value: 'Salad', description: 'Fresh mixed vegetables' }
        ]
        message = create(:message, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                   content_type: 'input_select', content_attributes: { items: items })

        expected_action = {
          button: I18n.t('conversations.messages.whatsapp.list_button_label'),
          sections: [
            {
              rows: items.map do |item|
                { id: item[:value], title: item[:title], description: item[:description] }
              end
            }
          ]
        }.to_json

        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: nil, to: '+123456789',
              interactive: {
                type: 'list',
                body: {
                  text: 'test'
                },
                action: expected_action
              },
              type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end
    end
  end

  describe '#send_interactive cta_url message' do
    context 'when called' do
      it 'calls message endpoints with cta_url payload including image header and footer' do
        message = create(:message, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                   content_attributes: {
                                     whatsapp_cta_url: {
                                       body: 'Check out our menu',
                                       display_text: 'See menu',
                                       url: 'https://example.com/menu',
                                       header_image: 'https://example.com/menu.jpg',
                                       footer: 'Open until 10pm'
                                     }
                                   })
        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: nil, to: '+123456789',
              interactive: {
                type: 'cta_url',
                body: { text: 'Check out our menu' },
                action: { name: 'cta_url', parameters: { display_text: 'See menu', url: 'https://example.com/menu' } },
                header: { type: 'image', image: { link: 'https://example.com/menu.jpg' } },
                footer: { text: 'Open until 10pm' }
              },
              type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'falls back to the message content as body and supports a text header' do
        message = create(:message, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                   content_attributes: {
                                     whatsapp_cta_url: { display_text: 'See menu', url: 'https://example.com/menu', header: 'Menu' }
                                   })
        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: nil, to: '+123456789',
              interactive: {
                type: 'cta_url',
                body: { text: 'test' },
                action: { name: 'cta_url', parameters: { display_text: 'See menu', url: 'https://example.com/menu' } },
                header: { type: 'text', text: 'Menu' }
              },
              type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', message)).to eq 'message_id'
      end

      it 'calls message endpoints with reply context for a cta_url reply' do
        cta_reply = create(:message, conversation: conversation, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                     content_attributes: {
                                       in_reply_to: message.id,
                                       whatsapp_cta_url: { display_text: 'See menu', url: 'https://example.com/menu' }
                                     })
        stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
          .with(
            body: {
              messaging_product: 'whatsapp', context: { message_id: 'external_id' }, to: '+123456789',
              interactive: {
                type: 'cta_url',
                body: { text: 'test' },
                action: { name: 'cta_url', parameters: { display_text: 'See menu', url: 'https://example.com/menu' } }
              },
              type: 'interactive'
            }.to_json
          ).to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
        expect(service.send_message('+123456789', cta_reply)).to eq 'message_id'
      end
    end
  end

  describe '#send_template' do
    let(:template_info) do
      {
        name: 'test_template',
        namespace: 'test_namespace',
        lang_code: 'en_US',
        parameters: [{ type: 'text', text: 'test' }]
      }
    end

    let(:template_body) do
      {
        messaging_product: 'whatsapp',
        recipient_type: 'individual', # Added recipient_type field
        to: '+123456789',
        type: 'template',
        template: {
          name: template_info[:name],
          language: {
            policy: 'deterministic',
            code: template_info[:lang_code]
          },
          components: template_info[:parameters] # Changed to use parameters directly (enhanced format)
        }
      }
    end

    context 'when called' do
      it 'calls message endpoints with template params for template messages' do
        stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
          .with(
            body: template_body.to_json
          )
          .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

        expect(service.send_template('+123456789', template_info, message)).to eq('message_id')
      end
    end
  end

  describe 'Messaging account selection' do
    let(:messages_url) { 'https://graph.facebook.com/v13.0/123456789/messages' }
    let(:template_info) { { name: 'test_template', namespace: 'test_namespace', lang_code: 'es', parameters: [] } }
    let(:messaging_target_ids) { ['123456789'] }

    before do
      stub_request(:get, %r{https://graph\.facebook\.com/v\d+\.\d+/debug_token})
        .to_return(status: 200, headers: response_headers,
                   body: { data: { granular_scopes: [{ scope: 'whatsapp_business_messaging', target_ids: messaging_target_ids }] } }.to_json)
    end

    it 'names the Messaging account on sends once a webhook confirmed it' do
      whatsapp_channel.confirm_messaging_account('123456789')
      template_send = stub_request(:post, messages_url)
                      .with(body: hash_including(type: 'template', messaging_account_id: '123456789'))
                      .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)
      text_send = stub_request(:post, messages_url)
                  .with(body: hash_including(type: 'text', messaging_account_id: '123456789'))
                  .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      service.send_template('+123456789', template_info, message)
      service.send_message('+123456789', message)

      expect(template_send).to have_been_requested
      expect(text_send).to have_been_requested
    end

    it 'leaves Meta to pick the Messaging account until a webhook confirms one' do
      unconfirmed_send = stub_request(:post, messages_url)
                         .with { |request| JSON.parse(request.body).exclude?('messaging_account_id') }
                         .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      service.send_template('+123456789', template_info, message)

      expect(unconfirmed_send).to have_been_requested
    end

    context 'when the token can only send through another Messaging account' do
      let(:messaging_target_ids) { ['555000111'] }

      it 'keeps leaving the pick to Meta after a webhook arrives through the stored WABA id' do
        whatsapp_channel.confirm_messaging_account('123456789')
        reply = stub_request(:post, messages_url)
                .with { |request| JSON.parse(request.body).exclude?('messaging_account_id') }
                .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

        service.send_message('+123456789', message)

        expect(reply).to have_been_requested
      end
    end
  end

  describe 'when the recipient is a Business-Scoped User ID (BSUID)' do
    # Meta requires a BSUID to be sent in the `recipient` field (with recipient_type: individual), not `to`.
    let(:bsuid) { 'BR.13491208655302741918' }
    let(:parent_bsuid) { 'IN.ENT.9081726354' }

    it 'sends a text message via the recipient field instead of to' do
      stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
        .with(
          body: {
            messaging_product: 'whatsapp',
            context: nil,
            recipient_type: 'individual',
            recipient: bsuid,
            text: { body: message.content },
            type: 'text'
          }.to_json
        )
        .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      expect(service.send_message(bsuid, message)).to eq 'message_id'
    end

    it 'sends a text message to a parent BSUID via the recipient field instead of to' do
      stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
        .with(
          body: {
            messaging_product: 'whatsapp',
            context: nil,
            recipient_type: 'individual',
            recipient: parent_bsuid,
            text: { body: message.content },
            type: 'text'
          }.to_json
        )
        .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      expect(service.send_message(parent_bsuid, message)).to eq 'message_id'
    end

    it 'sends a template via the recipient field instead of to' do
      template_info = { name: 'test_template', namespace: 'test_namespace', lang_code: 'en_US', parameters: [] }
      stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
        .with(body: hash_including({ messaging_product: 'whatsapp', recipient_type: 'individual', recipient: bsuid, type: 'template' }))
        .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      expect(service.send_template(bsuid, template_info, message)).to eq 'message_id'
    end

    it 'sends an interactive message via the recipient field instead of to' do
      interactive_message = create(:message, message_type: :outgoing, content: 'test', inbox: whatsapp_channel.inbox,
                                             content_type: 'input_select',
                                             content_attributes: { items: [{ title: 'Burito', value: 'Burito' }] })
      stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
        .with(body: hash_including({ messaging_product: 'whatsapp', recipient_type: 'individual', recipient: bsuid, type: 'interactive' }))
        .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      expect(service.send_message(bsuid, interactive_message)).to eq 'message_id'
    end

    it 'sends an attachment via the recipient field instead of to' do
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      attachment.save!

      stub_request(:post, 'https://graph.facebook.com/v24.0/123456789/messages')
        .with(body: hash_including({ messaging_product: 'whatsapp', recipient_type: 'individual', recipient: bsuid, type: 'image' }))
        .to_return(status: 200, body: whatsapp_response.to_json, headers: response_headers)

      expect(service.send_message(bsuid, message)).to eq 'message_id'
    end
  end

  describe '#sync_templates' do
    context 'when called' do
      context 'with a business management token' do
        let(:business_management_token) { 'business-token' }

        before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true) }

        it 'uses it instead of the provider API key' do
          request = stub_request(
            :get,
            'https://graph.facebook.com/v14.0/123456789/message_templates'
          ).with(
            headers: { 'Authorization' => 'Bearer business-token' }
          ).to_return(status: 200, headers: response_headers, body: { data: [] }.to_json)

          subject.sync_templates

          expect(request).to have_been_requested
        end
      end

      context 'without a business management token' do
        before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true) }

        it 'uses the provider API key' do
          request = stub_request(
            :get,
            'https://graph.facebook.com/v14.0/123456789/message_templates'
          ).with(
            headers: { 'Authorization' => 'Bearer test_key' }
          ).to_return(status: 200, headers: response_headers, body: { data: [] }.to_json)

          subject.sync_templates

          expect(request).to have_been_requested
        end
      end

      context 'with a stored business management token outside Chatwoot Cloud' do
        let(:business_management_token) { 'business-token' }

        before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false) }

        it 'uses the provider API key' do
          request = stub_request(
            :get,
            'https://graph.facebook.com/v14.0/123456789/message_templates'
          ).with(
            headers: { 'Authorization' => 'Bearer test_key' }
          ).to_return(status: 200, headers: response_headers, body: { data: [] }.to_json)

          subject.sync_templates

          expect(request).to have_been_requested
        end
      end

      it 'updated the message templates' do
        request_headers = { 'Authorization' => 'Bearer test_key' }
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates')
          .with(headers: request_headers)
          .to_return(
            status: 200,
            headers: response_headers,
            body: {
              data: [{ id: '123456789', name: 'test_template' }],
              paging: {
                cursors: { after: 'cursor-1' },
                next: 'https://graph.facebook.com/v14.0/123456789/message_templates?after=cursor-1&access_token=test_key'
              }
            }.to_json
          )
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates?after=cursor-1')
          .with(headers: request_headers)
          .to_return(
            status: 200,
            headers: response_headers,
            body: {
              data: [{ id: '123456789', name: 'next_template' }],
              paging: {
                cursors: { after: 'cursor-2' },
                next: 'https://graph.facebook.com/v14.0/123456789/message_templates?after=cursor-2&access_token=test_key'
              }
            }.to_json
          )
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates?after=cursor-2')
          .with(headers: request_headers)
          .to_return(
            status: 200,
            headers: response_headers,
            body: { data: [{ id: '123456789', name: 'last_template' }] }.to_json
          )

        timstamp = whatsapp_channel.reload.message_templates_last_updated
        expect(whatsapp_channel.account).to receive(:update_cache_key).with('inbox').and_call_original
        subject.sync_templates
        expect(whatsapp_channel.reload.message_templates.first).to eq({ id: '123456789', name: 'test_template' }.stringify_keys)
        expect(whatsapp_channel.reload.message_templates.second).to eq({ id: '123456789', name: 'next_template' }.stringify_keys)
        expect(whatsapp_channel.reload.message_templates.last).to eq({ id: '123456789', name: 'last_template' }.stringify_keys)
        expect(whatsapp_channel.reload.message_templates_last_updated).not_to eq(timstamp)
      end

      it 'does not bump the inbox cache key when no templates are returned' do
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates')
          .with(headers: { 'Authorization' => 'Bearer test_key' })
          .to_return(status: 200, headers: response_headers, body: { data: [] }.to_json)

        expect(whatsapp_channel.account).not_to receive(:update_cache_key)
        subject.sync_templates
      end

      context 'when the stored business account is not a Messaging account' do
        let(:not_a_messaging_account) do
          { error: { message: 'Invalid parameter', type: 'OAuthException', code: 100, error_subcode: 2_388_339 } }
        end
        let(:phone_numbers_url) { 'https://graph.facebook.com/v22.0/987654321/phone_numbers' }

        before do
          stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates')
            .to_return(status: 400, headers: response_headers, body: not_a_messaging_account.to_json)
          stub_request(:get, 'https://graph.facebook.com/v14.0/987654321/message_templates')
            .to_return(status: 200, headers: response_headers, body: { data: [{ id: '1', name: 'moved_template' }] }.to_json)
        end

        def stub_phone_numbers(token, pages)
          pages.each_with_index do |ids, index|
            paging = index < pages.size - 1 ? { cursors: { after: "page-#{index + 1}" }, next: 'next-page' } : {}
            stub_request(:get, phone_numbers_url)
              .with(headers: { 'Authorization' => "Bearer #{token}" }, query: index.zero? ? {} : { after: "page-#{index}" })
              .to_return(status: 200, headers: response_headers, body: { data: ids.map { |id| { id: id } }, paging: paging }.to_json)
          end
        end

        it 'switches to the account its webhooks arrive on and syncs its templates' do
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('test_key', [%w[111], %w[123456789]])

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('987654321')
          expect(whatsapp_channel.message_templates).to eq([{ 'id' => '1', 'name' => 'moved_template' }])
        end

        it 'stores the recovered templates before refreshing the inbox cache' do
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('test_key', [%w[123456789]])
          account = whatsapp_channel.account
          allow(whatsapp_channel).to receive(:account).and_return(account)
          stored_templates = []
          allow(account).to receive(:update_cache_key) { stored_templates << Channel::Whatsapp.find(whatsapp_channel.id).message_templates }

          subject.sync_templates

          expect(stored_templates.last).to eq([{ 'id' => '1', 'name' => 'moved_template' }])
        end

        it 'keeps the stored account when the number is not listed under the recorded one' do
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('test_key', [%w[111]])

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config)
            .to include('business_account_id' => '123456789', 'webhook_messaging_account_id' => '987654321')
        end

        it 'keeps the stored account when the recorded one cannot be read' do
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_request(:get, phone_numbers_url).to_return(status: 400, headers: response_headers, body: not_a_messaging_account.to_json)

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('123456789')
        end

        it 'keeps the stored account when no other account was recorded' do
          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('123456789')
        end

        it 'clears the old account templates when the new account has none' do
          whatsapp_channel.update!(message_templates: [{ 'name' => 'old_template' }])
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('test_key', [%w[123456789]])
          stub_request(:get, 'https://graph.facebook.com/v14.0/987654321/message_templates')
            .to_return(status: 200, headers: response_headers, body: { data: [] }.to_json)

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('987654321')
          expect(whatsapp_channel.message_templates).to eq({})
        end

        it 'refreshes the inbox cache once after a switch' do
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('test_key', [%w[123456789]])
          allow(Redis::Alfred).to receive(:setex).and_call_original

          subject.sync_templates

          expect(Redis::Alfred).to have_received(:setex)
            .with("idb-cache-key-account-#{whatsapp_channel.account_id}-inbox", anything, anything).once
        end

        it 'checks the recorded account with both the business management token and the api key' do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          whatsapp_channel.update!(business_management_token: 'business-token')
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('business-token', [%w[123456789]])
          stub_phone_numbers('test_key', [%w[123456789]])

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('987654321')
        end

        it 'keeps the stored account when the api key cannot read the recorded one' do
          allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
          whatsapp_channel.update!(business_management_token: 'business-token')
          whatsapp_channel.record_webhook_messaging_account('987654321')
          stub_phone_numbers('business-token', [%w[123456789]])
          stub_request(:get, phone_numbers_url).with(headers: { 'Authorization' => 'Bearer test_key' })
                                               .to_return(status: 400, headers: response_headers, body: not_a_messaging_account.to_json)

          subject.sync_templates

          expect(whatsapp_channel.reload.provider_config['business_account_id']).to eq('123456789')
        end
      end

      it 'keeps the stored business account when templates fail for another reason' do
        whatsapp_channel.record_webhook_messaging_account('987654321')
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates')
          .with(headers: { 'Authorization' => 'Bearer test_key' })
          .to_return(status: 401)

        subject.sync_templates

        expect(whatsapp_channel.reload.provider_config)
          .to include('business_account_id' => '123456789', 'webhook_messaging_account_id' => '987654321')
      end

      it 'updates message_templates_last_updated even when template request fails' do
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates')
          .with(headers: { 'Authorization' => 'Bearer test_key' })
          .to_return(status: 401)

        timstamp = whatsapp_channel.reload.message_templates_last_updated
        subject.sync_templates
        expect(whatsapp_channel.reload.message_templates_last_updated).not_to eq(timstamp)
      end
    end
  end

  describe '#validate_provider_config' do
    context 'when called' do
      it 'returns true if valid' do
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates?access_token=test_key')
        expect(subject.validate_provider_config?).to be(true)
        expect(whatsapp_channel.errors.present?).to be(false)
      end

      it 'returns false if invalid' do
        stub_request(:get, 'https://graph.facebook.com/v14.0/123456789/message_templates?access_token=test_key').to_return(status: 401)
        expect(subject.validate_provider_config?).to be(false)
      end
    end
  end

  describe 'Ability to configure Base URL' do
    context 'when environment variable WHATSAPP_CLOUD_BASE_URL is not set' do
      it 'uses the default base url' do
        expect(subject.send(:api_base_path)).to eq('https://graph.facebook.com')
      end
    end

    context 'when environment variable WHATSAPP_CLOUD_BASE_URL is set' do
      it 'uses the base url from the environment variable' do
        with_modified_env WHATSAPP_CLOUD_BASE_URL: 'http://test.com' do
          expect(subject.send(:api_base_path)).to eq('http://test.com')
        end
      end
    end
  end

  describe '#handle_error' do
    let(:error_message) { 'Invalid message format' }
    let(:error_response) do
      {
        'error' => {
          'message' => error_message,
          'code' => 100
        }
      }
    end

    let(:error_response_object) do
      instance_double(
        HTTParty::Response,
        body: error_response.to_json,
        parsed_response: error_response
      )
    end

    before do
      allow(Rails.logger).to receive(:error)
    end

    context 'when there is a message' do
      it 'logs error and updates message status' do
        service.instance_variable_set(:@message, message)
        service.send(:handle_error, error_response_object, message)

        expect(message.reload.status).to eq('failed')
        expect(message.reload.external_error).to eq(error_message)
      end
    end

    context 'when error message is blank' do
      let(:error_response_object) do
        instance_double(
          HTTParty::Response,
          body: '{}',
          parsed_response: {}
        )
      end

      it 'logs error but does not update message' do
        service.instance_variable_set(:@message, message)
        service.send(:handle_error, error_response_object, message)

        expect(message.reload.status).not_to eq('failed')
        expect(message.reload.external_error).to be_nil
      end
    end
  end

  describe 'CSAT template methods' do
    let(:mock_csat_template_service) { instance_double(Whatsapp::CsatTemplateService) }
    let(:expected_template_name) { "customer_satisfaction_survey_#{whatsapp_channel.inbox.id}" }
    let(:template_config) do
      {
        name: expected_template_name,
        language: 'en',
        category: 'UTILITY'
      }
    end

    before do
      allow(Whatsapp::CsatTemplateService).to receive(:new)
        .with(whatsapp_channel)
        .and_return(mock_csat_template_service)
    end

    describe '#create_csat_template' do
      it 'delegates to csat_template_service with correct config' do
        allow(mock_csat_template_service).to receive(:create_template)
          .with(template_config)
          .and_return({ success: true, template_id: '123' })

        result = service.create_csat_template(template_config)

        expect(mock_csat_template_service).to have_received(:create_template).with(template_config)
        expect(result).to eq({ success: true, template_id: '123' })
      end
    end

    describe '#delete_csat_template' do
      it 'delegates to csat_template_service with default template name' do
        allow(mock_csat_template_service).to receive(:delete_template)
          .with(expected_template_name)
          .and_return({ success: true })

        result = service.delete_csat_template

        expect(mock_csat_template_service).to have_received(:delete_template).with(expected_template_name)
        expect(result).to eq({ success: true })
      end

      it 'delegates to csat_template_service with custom template name' do
        custom_template_name = 'custom_csat_template'
        allow(mock_csat_template_service).to receive(:delete_template)
          .with(custom_template_name)
          .and_return({ success: true })

        result = service.delete_csat_template(custom_template_name)

        expect(mock_csat_template_service).to have_received(:delete_template).with(custom_template_name)
        expect(result).to eq({ success: true })
      end
    end

    describe '#get_template_status' do
      it 'delegates to csat_template_service with template name' do
        template_name = 'customer_survey_template'
        expected_response = { success: true, template: { status: 'APPROVED' } }
        allow(mock_csat_template_service).to receive(:get_template_status)
          .with(template_name)
          .and_return(expected_response)

        result = service.get_template_status(template_name)

        expect(mock_csat_template_service).to have_received(:get_template_status).with(template_name)
        expect(result).to eq(expected_response)
      end
    end

    describe 'csat_template_service memoization' do
      it 'creates and memoizes the csat_template_service instance' do
        allow(Whatsapp::CsatTemplateService).to receive(:new)
          .with(whatsapp_channel)
          .and_return(mock_csat_template_service)
        allow(mock_csat_template_service).to receive(:get_template_status)
          .and_return({ success: true })

        # Call multiple methods that use the service
        service.get_template_status('test1')
        service.get_template_status('test2')

        # Verify the service was only instantiated once
        expect(Whatsapp::CsatTemplateService).to have_received(:new).once
      end
    end
  end
end
