# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join 'spec/models/concerns/liquidable_shared.rb'

RSpec.describe Message do
  before do
    # rubocop:disable RSpec/AnyInstance
    allow_any_instance_of(described_class).to receive(:reindex_for_search).and_return(true)
    # rubocop:enable RSpec/AnyInstance
  end

  context 'with validations' do
    it { is_expected.to validate_presence_of(:inbox_id) }
    it { is_expected.to validate_presence_of(:conversation_id) }
    it { is_expected.to validate_presence_of(:account_id) }
  end

  context 'when validating whatsapp_cta_url' do
    let(:whatsapp_channel) do
      create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    end
    let(:conversation) { create(:conversation, inbox: whatsapp_channel.inbox, account: whatsapp_channel.account) }

    it 'is valid with valid whatsapp_cta_url parameters' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: 'Check out our menu',
                          header: 'Our Special Menu',
                          footer: 'Open until 10pm'
                        }
                      })
      expect(message.valid?).to be true
    end

    it 'populates message content from whatsapp_cta_url body when top-level content is omitted' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content: nil, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: 'Check out our menu'
                        }
                      })
      expect(message.valid?).to be true
      expect(message.content).to eq('Check out our menu')
      expect(message.content_attributes[:whatsapp_cta_url].with_indifferent_access).not_to have_key(:body)
    end

    it 'rejects whatsapp_cta_url when fallback Liquid content renders blank' do
      conversation.contact.update!(email: nil)
      message = build(:message, conversation: conversation, message_type: :outgoing, content: '{{contact.email}}', content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body or message content is required for whatsapp_cta_url')
    end

    it 'rejects body-only whatsapp_cta_url when Liquid body renders blank' do
      conversation.contact.update!(email: nil)
      message = build(:message, conversation: conversation, message_type: :outgoing, content: nil, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: '{{contact.email}}'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body or message content is required for whatsapp_cta_url')
    end

    it 'rejects whatsapp_cta_url on non-WhatsApp Cloud inboxes' do
      default_whatsapp = create(:channel_whatsapp, provider: 'default', sync_templates: false, validate_provider_config: false)
      default_conversation = create(:conversation, inbox: default_whatsapp.inbox, account: default_whatsapp.account)
      message = build(:message, conversation: default_conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: 'Check out our menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('whatsapp_cta_url is only supported for WhatsApp Cloud inboxes')
    end

    it 'rejects whatsapp_cta_url on competing content types such as input_select' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_type: 'input_select',
                                content_attributes: {
                                  items: [{ title: 'Option 1', value: 'opt_1' }],
                                  whatsapp_cta_url: {
                                    display_text: 'See menu',
                                    url: 'https://example.com/menu',
                                    body: 'Check out our menu'
                                  }
                                })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('whatsapp_cta_url is only supported on outgoing non-private text messages')
    end

    it 'adds error when whatsapp_cta_url is not a hash' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: 'invalid_string'
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('whatsapp_cta_url should be a hash.')
    end

    it 'adds error when missing required display_text or url' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          body: 'Check out our menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('display_text is required for whatsapp_cta_url')
      expect(message.errors[:content_attributes]).to include('url is required for whatsapp_cta_url')
    end

    it 'adds error when url is not a valid HTTP or HTTPS URL' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'not-a-url',
                          body: 'Check out our menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('url must be a valid HTTP(S) URL for whatsapp_cta_url')
    end

    it 'adds error when header_image is malformed or combined with header text' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: 'Check out our menu',
                          header: 'Menu',
                          header_image: 'ftp://example.com/menu.jpg'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('header_image must be a valid HTTP(S) URL for whatsapp_cta_url')
      expect(message.errors[:content_attributes]).to include('cannot specify both header and header_image for whatsapp_cta_url')
    end

    it 'adds error when whatsapp_cta_url contains non-canonical keys' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          button_label: 'See menu',
                          link: 'https://example.com/menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes].any? { |e| e.include?('contains invalid keys for whatsapp_cta_url') }).to be true
    end

    it 'adds error when both whatsapp_cta_url body and message content are blank' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content: nil, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body or message content is required for whatsapp_cta_url')
    end

    it 'accepts display_text and body at the Meta length limits' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'a' * 20,
                          url: 'https://example.com/menu',
                          body: 'b' * 1024
                        }
                      })
      expect(message.valid?).to be true
    end

    it 'adds error when display_text exceeds 20 characters' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'a' * 21,
                          url: 'https://example.com/menu',
                          body: 'Check out our menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('display_text must be at most 20 characters for whatsapp_cta_url')
    end

    it 'adds error when body exceeds 1024 characters' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu',
                          body: 'b' * 1025
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body must be at most 1024 characters for whatsapp_cta_url')
    end

    it 'adds error when fallback message content exceeds 1024 characters' do
      message = build(:message, conversation: conversation, message_type: :outgoing, content: 'c' * 1025, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body must be at most 1024 characters for whatsapp_cta_url')
    end

    it 'adds error when rendered WhatsApp outgoing_content expands past 1024 characters' do
      expanding_markdown = "100000. a\n#{Array.new(140, '1. a').join("\n")}"
      expect(expanding_markdown.length).to be <= 1024

      message = build(:message, conversation: conversation, message_type: :outgoing, content: expanding_markdown, content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'See menu',
                          url: 'https://example.com/menu'
                        }
                      })
      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('body must be at most 1024 characters for whatsapp_cta_url')
    end

    it 'renders Liquid variables across all textual whatsapp_cta_url fields before validation' do
      conversation.contact.update!(name: 'Ada')
      message = build(:message, conversation: conversation, message_type: :outgoing, content: 'Summary', content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'Hi {{contact.name}}',
                          url: 'https://example.com/menu',
                          body: 'Welcome {{contact.name}}',
                          header: 'Hello {{contact.name}}',
                          footer: 'Thanks {{contact.name}}'
                        }
                      })

      expect(message.valid?).to be true
      cta = message.content_attributes[:whatsapp_cta_url].with_indifferent_access
      expect(cta).to include(
        display_text: 'Hi Ada',
        body: 'Welcome Ada',
        header: 'Hello Ada',
        footer: 'Thanks Ada',
        url: 'https://example.com/menu'
      )
    end

    it 'adds error when Liquid expansion pushes display_text past 20 characters' do
      conversation.contact.update!(name: 'Alexandria Montgomery')
      message = build(:message, conversation: conversation, message_type: :outgoing, content: 'Summary', content_attributes: {
                        whatsapp_cta_url: {
                          display_text: 'Hi {{contact.name}}',
                          url: 'https://example.com/menu'
                        }
                      })

      expect(message.valid?).to be false
      expect(message.errors[:content_attributes]).to include('display_text must be at most 20 characters for whatsapp_cta_url')
    end

    it 'promotes rendered whatsapp_cta_url body into content when Liquid content renders blank' do
      conversation.contact.update!(name: 'Ada')
      message = create(:message, conversation: conversation, message_type: :outgoing,
                                 content: '{{contact.custom_attributes.missing_field}}',
                                 content_attributes: {
                                   whatsapp_cta_url: {
                                     display_text: 'See menu',
                                     url: 'https://example.com/menu',
                                     body: 'Welcome {{contact.name}}'
                                   }
                                 })

      expect(message.content).to eq('Welcome Ada')
      expect(message.content_attributes[:whatsapp_cta_url].with_indifferent_access).not_to have_key(:body)
    end
  end

  describe 'length validations' do
    let!(:message) { create(:message) }

    context 'when it validates name length' do
      it 'valid when within limit' do
        message.content = 'a' * 120_000
        expect(message.valid?).to be true
      end

      it 'invalid when crossed the limit' do
        message.content = 'a' * 150_001
        message.processed_message_content = 'a' * 150_001
        message.valid?

        expect(message.errors[:processed_message_content]).to include('is too long (maximum is 150000 characters)')
        expect(message.errors[:content]).to include('is too long (maximum is 150000 characters)')
      end

      it 'adds error in case of message flooding' do
        with_modified_env 'CONVERSATION_MESSAGE_PER_MINUTE_LIMIT': '2' do
          conversation = message.conversation
          create(:message, conversation: conversation)
          conv_new_message = build(:message, conversation: message.conversation)

          expect(conv_new_message.valid?).to be false
          expect(conv_new_message.errors[:base]).to eq(['Too many messages'])
        end
      end
    end

    context 'when it validates source_id length' do
      it 'valid when source_id is within text limit (20000 chars)' do
        long_source_id = 'a' * 10_000
        message.source_id = long_source_id
        expect(message.valid?).to be true
      end

      it 'valid when source_id is exactly 20000 characters' do
        long_source_id = 'a' * 20_000
        message.source_id = long_source_id
        expect(message.valid?).to be true
      end

      it 'invalid when source_id exceeds text limit (20000 chars)' do
        long_source_id = 'a' * 20_001
        message.source_id = long_source_id
        message.valid?

        expect(message.errors[:source_id]).to include('is too long (maximum is 20000 characters)')
      end

      it 'handles long email Message-ID headers correctly' do
        # Simulate a long Message-ID like some email systems generate
        long_message_id = "msg-#{SecureRandom.hex(240)}@verylongdomainname.example.com"[0...500]
        message.source_id = long_message_id
        message.content_type = 'incoming_email'

        expect(message.valid?).to be true
        expect(message.source_id.length).to eq(500)
      end

      it 'allows nil source_id' do
        message.source_id = nil
        expect(message.valid?).to be true
      end

      it 'allows empty string source_id' do
        message.source_id = ''
        expect(message.valid?).to be true
      end
    end
  end

  describe 'concerns' do
    it_behaves_like 'liqudable'
  end

  describe 'message_filter_helpers' do
    context 'when webhook_sendable?' do
      [
        { type: :incoming, expected: true },
        { type: :outgoing, expected: true },
        { type: :template, expected: true },
        { type: :activity, expected: false }
      ].each do |scenario|
        it "returns #{scenario[:expected]} for #{scenario[:type]} message" do
          message = create(:message, message_type: scenario[:type])
          expect(message.webhook_sendable?).to eq(scenario[:expected])
        end
      end
    end
  end

  describe '#push_event_data' do
    subject(:push_event_data) { message.push_event_data }

    let(:message) { create(:message, echo_id: 'random-echo_id') }

    let(:expected_data) do
      {

        account_id: message.account_id,
        additional_attributes: message.additional_attributes,
        content_attributes: message.content_attributes,
        content_type: message.content_type,
        content: message.content,
        conversation_id: message.conversation.display_id,
        created_at: message.created_at.to_i,
        external_source_ids: message.external_source_ids,
        id: message.id,
        inbox_id: message.inbox_id,
        message_type: message.message_type_before_type_cast,
        private: message.private,
        processed_message_content: message.processed_message_content,
        sender_id: message.sender_id,
        sender_type: message.sender_type,
        source_id: message.source_id,
        status: message.status,
        updated_at: message.updated_at,
        conversation: {
          assignee_id: message.conversation.assignee_id,
          contact_inbox: {
            source_id: message.conversation.contact_inbox.source_id
          },
          last_activity_at: message.conversation.last_activity_at.to_i,
          last_message_at: message.conversation.last_message_at&.to_f,
          unread_count: message.conversation.unread_incoming_messages.count
        },
        sentiment: {},
        sender: message.sender.push_event_data,
        echo_id: 'random-echo_id'
      }
    end

    it 'returns push event payload' do
      expect(push_event_data).to eq(expected_data)
    end
  end

  describe '#widget_sender_data' do
    it 'returns only the type for a contact sender' do
      message = create(:message, message_type: :incoming, sender: create(:contact, email: 'jane@example.com'))

      expect(message.widget_sender_data).to eq(type: 'contact')
    end

    it 'returns the full event data for an agent sender' do
      message = create(:message, sender: create(:user))

      expect(message.widget_sender_data).to eq(message.sender.push_event_data)
    end
  end

  describe '#widget_push_event_data' do
    it 'keeps the message event and reduces a contact sender to its type' do
      message = create(:message, message_type: :incoming, sender: create(:contact, email: 'jane@example.com'))

      expect(message.widget_push_event_data).to eq(message.push_event_data.merge(sender: { type: 'contact' }))
    end

    it 'keeps an agent sender' do
      message = create(:message, sender: create(:user))

      expect(message.widget_push_event_data).to eq(message.push_event_data)
    end

    it 'keeps an agent bot sender with the inbox avatar fallback' do
      message = create(:message, sender: create(:agent_bot))

      expect(message.widget_push_event_data[:sender]).to eq(message.sender.push_event_data(message.inbox))
    end
  end

  describe 'message create event' do
    let!(:conversation) { create(:conversation) }

    before do
      conversation.reload
    end

    it 'updates the conversation first reply created at if it is the first outgoing message' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      outgoing_message = create(:message, message_type: :outgoing, conversation: conversation)

      expect(conversation.first_reply_created_at).to eq outgoing_message.created_at
      expect(conversation.waiting_since).to be_nil
    end

    it 'does not count a forwarded email as a reply to the contact' do
      create(:message, message_type: :outgoing, conversation: conversation, content_attributes: { forwarded_message_id: 1 })

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end

    it 'records the first reply to the contact after a forwarded email' do
      create(:message, message_type: :outgoing, conversation: conversation, content_attributes: { forwarded_message_id: 1 })
      reply = create(:message, message_type: :outgoing, conversation: conversation)

      expect(conversation.first_reply_created_at).to eq reply.created_at
    end

    it 'does not update the conversation first reply created at if the message is incoming' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :incoming, conversation: conversation)

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end

    it 'does not update the conversation first reply created at if the message is template' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :template, conversation: conversation)

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end

    it 'does not update the conversation first reply created at if the message is activity' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :activity, conversation: conversation)

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end

    it 'does not update the conversation first reply created at if the message is a private message' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :outgoing, conversation: conversation, private: true)

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      next_message = create(:message, message_type: :outgoing, conversation: conversation)
      expect(conversation.first_reply_created_at).to eq next_message.created_at
      expect(conversation.waiting_since).to be_nil
    end

    it 'does not update first reply if the message is sent as campaign' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :outgoing, conversation: conversation, additional_attributes: { campaign_id: 1 })

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end

    it 'does not update first reply if the message is sent by automation' do
      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at

      create(:message, message_type: :outgoing, conversation: conversation, content_attributes: { automation_rule_id: 1 })

      expect(conversation.first_reply_created_at).to be_nil
      expect(conversation.waiting_since).to eq conversation.created_at
    end
  end

  describe '#reopen_conversation' do
    let(:conversation) { create(:conversation) }
    let(:message) { build(:message, message_type: :incoming, conversation: conversation) }

    it 'reopens resolved conversation when the message is from a contact' do
      conversation.update!(status: :resolved, ai_assignee: create(:agent_bot, account: conversation.account))
      message.save!
      expect(conversation.reload).to have_attributes(status: 'open', ai_assignee_type: nil, assignee_agent_bot_id: nil)
    end

    it 'reopens snoozed conversation when the message is from a contact' do
      conversation.update!(status: :snoozed, ai_assignee: create(:agent_bot, account: conversation.account))
      message.save!
      expect(conversation.reload).to have_attributes(status: 'open', ai_assignee_type: nil, assignee_agent_bot_id: nil)
    end

    it 'will not reopen if the conversation is muted' do
      conversation.resolved!
      conversation.mute!
      message.save!
      expect(message.conversation.open?).to be false
    end

    it 'will mark the conversation as pending if the agent bot is active' do
      agent_bot = create(:agent_bot, account: conversation.account)
      inbox = conversation.inbox
      inbox.agent_bot = agent_bot
      inbox.save!
      conversation.update!(status: :resolved, ai_assignee: agent_bot)
      message.save!
      expect(conversation.open?).to be false
      expect(conversation.pending?).to be true
      expect(conversation.reload.ai_assignee).to eq(agent_bot)
    end
  end

  describe '#mark_pending_conversation_as_open_for_human_response' do
    let(:conversation) { create(:conversation, status: :pending) }

    it 'does not mark the conversation open when pending is used without captain' do
      create(:message, message_type: :outgoing, conversation: conversation)
      expect(conversation.reload.pending?).to be true
    end
  end

  describe '#waiting since' do
    let(:conversation) { create(:conversation) }
    let(:agent) { create(:user, account: conversation.account) }
    let(:message) { build(:message, conversation: conversation) }

    it 'resets the waiting_since if an agent sent a reply' do
      message.message_type = :outgoing
      message.sender = agent
      message.save!

      expect(conversation.waiting_since).to be_nil
    end

    it 'sets the waiting_since if there is an incoming message' do
      conversation.update(waiting_since: nil)
      message.message_type = :incoming
      message.save!

      expect(conversation.waiting_since).not_to be_nil
    end

    it 'does not overwrite the previous value if there are newer messages' do
      old_waiting_since = conversation.waiting_since
      message.message_type = :incoming
      message.save!
      conversation.reload

      expect(conversation.waiting_since).to eq old_waiting_since
    end

    context 'when bot has responded to the conversation' do
      let(:agent_bot) { create(:agent_bot, account: conversation.account) }

      before do
        # Create initial customer message
        create(:message, conversation: conversation, message_type: :incoming,
                         created_at: 2.hours.ago)
        conversation.update(waiting_since: 2.hours.ago)

        # Bot responds
        create(:message, conversation: conversation, message_type: :outgoing,
                         sender: agent_bot, created_at: 1.hour.ago)
      end

      it 'resets waiting_since when customer sends a new message after bot response' do
        new_message = build(:message, conversation: conversation, message_type: :incoming)
        new_message.save!

        conversation.reload
        expect(conversation.waiting_since).to be_within(1.second).of(new_message.created_at)
      end

      it 'does not reset waiting_since if last response was from human agent' do
        # Human agent responds (clears waiting_since)
        create(:message, conversation: conversation, message_type: :outgoing,
                         sender: agent)
        conversation.reload
        expect(conversation.waiting_since).to be_nil

        # Customer sends new message
        new_message = build(:message, conversation: conversation, message_type: :incoming)
        new_message.save!

        conversation.reload
        expect(conversation.waiting_since).to be_within(1.second).of(new_message.created_at)
      end

      it 'clears waiting_since when bot responds' do
        # After the bot response in before block, waiting_since should already be cleared
        conversation.reload
        expect(conversation.waiting_since).to be_nil

        # Customer sends another message
        create(:message, conversation: conversation, message_type: :incoming,
                         created_at: 30.minutes.ago)
        conversation.reload
        expect(conversation.waiting_since).to be_within(1.second).of(30.minutes.ago)

        # Another bot response should clear it again
        create(:message, conversation: conversation, message_type: :outgoing,
                         sender: agent_bot, created_at: 15.minutes.ago)

        conversation.reload
        expect(conversation.waiting_since).to be_nil
      end
    end

    context 'when bot response should preserve waiting_since' do
      let(:agent_bot) { create(:agent_bot, account: conversation.account) }

      it 'does not clear waiting_since when preserve_waiting_since is set' do
        original_waiting_since = 45.minutes.ago
        conversation.update!(waiting_since: original_waiting_since)

        create(
          :message,
          conversation: conversation,
          message_type: :outgoing,
          sender: agent_bot,
          preserve_waiting_since: true
        )

        expect(conversation.reload.waiting_since).to be_within(1.second).of(original_waiting_since)
      end
    end
  end

  context 'with webhook_data' do
    it 'contains the message attachment when attachment is present' do
      message = create(:message)
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      attachment.save!
      expect(message.webhook_data.key?(:attachments)).to be true
    end

    it 'does not contain the message attachment when attachment is not present' do
      message = create(:message)
      expect(message.webhook_data.key?(:attachments)).to be false
    end

    it 'contains the message status' do
      message = create(:message, status: :delivered)
      expect(message.webhook_data[:status]).to eq('delivered')
    end

    it 'uses raw content without markdown rendering for webhook content' do
      message = create(:message, content: 'Test **bold** content')

      webhook_data = message.webhook_data
      expect(webhook_data[:content]).to eq('Test **bold** content')
    end

    it 'includes CSAT survey link in webhook content for input_csat messages' do
      inbox = create(:inbox, channel: create(:channel_api))
      conversation = create(:conversation, inbox: inbox)
      message = create(:message, conversation: conversation, content_type: 'input_csat', content: 'Rate your experience')

      expect(message.webhook_data[:content]).to include('survey/responses/')
    end
  end

  context 'when message is created' do
    let(:message) { build(:message, account: create(:account)) }

    it 'updates conversation last_activity_at when created' do
      message.save!
      expect(message.created_at).to eq message.conversation.last_activity_at
    end

    it 'keeps the latest public message across internal activity and delayed messages' do
      conversation = message.conversation
      account = conversation.account
      newest = Time.current.change(usec: 123_456)
      public_reply = create(:message, :bot_message, conversation: conversation, account: account, created_at: newest)
      create(:message, conversation: conversation, account: account, created_at: newest + 1.minute, private: true)
      create(:message, conversation: conversation, account: account, created_at: newest + 2.minutes, message_type: :activity)
      create(:message, conversation: conversation, account: account, created_at: newest - 1.minute)
      public_reply.update!(status: :read)

      expect(conversation.reload.last_message_at).to eq(newest)
      expect(conversation.push_event_data[:last_message_at]).to eq(newest.to_f)
      template = create(:message, conversation: conversation, account: account, message_type: :template, created_at: newest + 1.hour)
      expect(template.push_event_data[:conversation][:last_message_at]).to eq((newest + 1.hour).to_f)
    end

    it 'rolls back the message if its conversation activity cannot be saved' do
      conversation = message.conversation
      allow(conversation).to receive(:record_message_activity!).and_raise(ActiveRecord::StatementInvalid)

      expect { message.save! }.to raise_error(ActiveRecord::StatementInvalid)
      expect(conversation.messages).to be_empty
      expect(conversation.reload.last_message_at).to be_nil
    end

    it 'updates contact last_activity_at when created' do
      expect { message.save! }.to(change { message.sender.last_activity_at })
    end

    it 'triggers ::MessageTemplates::HookExecutionService' do
      hook_execution_service = double
      allow(MessageTemplates::HookExecutionService).to receive(:new).and_return(hook_execution_service)
      allow(hook_execution_service).to receive(:perform).and_return(true)

      message.save!

      expect(MessageTemplates::HookExecutionService).to have_received(:new).with(message: message)
      expect(hook_execution_service).to have_received(:perform)
    end

    context 'with conversation continuity' do
      let(:inbox_with_continuity) do
        create(:inbox, account: message.account,
                       channel: build(:channel_widget, account: message.account, continuity_via_email: true))
      end

      it 'schedules email notification for outgoing messages in website channel' do
        message.inbox = inbox_with_continuity
        message.conversation.update!(inbox: inbox_with_continuity)
        message.conversation.contact.update!(email: 'test@example.com')
        message.message_type = 'outgoing'

        ActiveJob::Base.queue_adapter = :test
        allow(Redis::Alfred).to receive(:set).and_return(true)
        perform_enqueued_jobs(only: SendReplyJob) do
          expect { message.save! }.to have_enqueued_job(ConversationReplyEmailJob).with(message.conversation.id, kind_of(Integer)).on_queue('mailers')
        end
      end

      it 'does not schedule email for website channel if continuity is disabled' do
        inbox_without_continuity = create(:inbox, account: message.account,
                                                  channel: build(:channel_widget, account: message.account, continuity_via_email: false))
        message.inbox = inbox_without_continuity
        message.conversation.update!(inbox: inbox_without_continuity)
        message.conversation.contact.update!(email: 'test@example.com')
        message.message_type = 'outgoing'

        ActiveJob::Base.queue_adapter = :test
        expect { message.save! }.not_to have_enqueued_job(ConversationReplyEmailJob)
      end

      it 'does not schedule email for private notes' do
        message.inbox = inbox_with_continuity
        message.conversation.update!(inbox: inbox_with_continuity)
        message.conversation.contact.update!(email: 'test@example.com')
        message.private = true
        message.message_type = 'outgoing'

        ActiveJob::Base.queue_adapter = :test
        expect { message.save! }.not_to have_enqueued_job(ConversationReplyEmailJob)
      end

      it 'calls SendReplyJob for all channels' do
        allow(SendReplyJob).to receive(:perform_later).and_return(true)
        message.message_type = 'outgoing'
        message.save!
        expect(SendReplyJob).to have_received(:perform_later).with(message.id)
      end
    end
  end

  context 'when content_type is blank' do
    let(:message) { build(:message, content_type: nil, account: create(:account)) }

    it 'sets content_type as text' do
      message.save!
      expect(message.content_type).to eq 'text'
    end
  end

  context 'when processed_message_content is blank' do
    let(:message) { build(:message, content_type: :text, account: create(:account), content: 'Processed message content') }

    it 'sets content_type as text' do
      message.save!
      expect(message.processed_message_content).to eq message.content
    end
  end

  context 'when attachments size maximum' do
    let(:message) { build(:message, content_type: nil, account: create(:account)) }

    it 'add errors to message for attachment size is more than allowed limit' do
      16.times.each do
        attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
        attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      end

      expect(message.errors.messages).to eq({ attachments: ['exceeded maximum allowed'] })
    end
  end

  context 'when email notifiable message' do
    let(:message) { build(:message, content_type: nil, account: create(:account)) }

    it 'return false if private message' do
      message.private = true
      message.message_type = 'outgoing'
      expect(message.email_notifiable_message?).to be false
    end

    it 'return false if incoming message' do
      message.private = false
      message.message_type = 'incoming'
      expect(message.email_notifiable_message?).to be false
    end

    it 'return false if activity message' do
      message.private = false
      message.message_type = 'activity'
      expect(message.email_notifiable_message?).to be false
    end

    it 'return false if message type is template and content type is not input_csat or text' do
      message.private = false
      message.message_type = 'template'
      message.content_type = 'incoming_email'
      expect(message.email_notifiable_message?).to be false
    end

    it 'return true if not private and not incoming and message content type is input_csat or text' do
      message.private = false
      message.message_type = 'template'
      message.content_type = 'text'
      expect(message.email_notifiable_message?).to be true
    end
  end

  context 'when facebook channel with unavailable story link' do
    let(:instagram_message) { create(:message, :instagram_story_mention) }

    before do
      # stubbing the request to facebook api during the message creation
      stub_request(:get, %r{https://graph.facebook.com/.*}).to_return(status: 200, body: {
        story: { mention: { link: 'http://graph.facebook.com/test-story-mention', id: '17920786367196703' } },
        from: { username: 'Sender-id-1', id: 'Sender-id-1' },
        id: 'instagram-message-id-1234'
      }.to_json, headers: {})
    end

    it 'keeps the attachment for deleted stories' do
      expect(instagram_message.attachments.count).to eq 1
      stub_request(:get, %r{https://graph.facebook.com/.*}).to_return(status: 404)
      instagram_message.push_event_data
      expect(instagram_message.reload.attachments.count).to eq 1
    end

    it 'keeps the attachment for expired stories' do
      expect(instagram_message.attachments.count).to eq 1
      # for expired stories, the link will be empty
      stub_request(:get, %r{https://graph.facebook.com/.*}).to_return(status: 200, body: {
        story: { mention: { link: '', id: '17920786367196703' } }
      }.to_json, headers: {})
      instagram_message.push_event_data
      expect(instagram_message.reload.attachments.count).to eq 1
    end
  end

  describe '#ensure_in_reply_to' do
    let(:conversation) { create(:conversation) }
    let(:message) { create(:message, conversation: conversation, source_id: 12_345) }

    context 'when in_reply_to is present' do
      let(:content_attributes) { { in_reply_to: message.id } }
      let(:new_message) { build(:message, conversation: conversation, content_attributes: content_attributes) }

      it 'sets in_reply_to_external_id based on the source_id of the referenced message' do
        new_message.send(:ensure_in_reply_to)
        expect(new_message.content_attributes[:in_reply_to_external_id]).to eq(message.source_id)
      end
    end

    context 'when in_reply_to is not present' do
      let(:content_attributes) { { in_reply_to_external_id: message.source_id } }
      let(:new_message) { build(:message, conversation: conversation, content_attributes: content_attributes) }

      it 'sets in_reply_to based on the source_id of the referenced message' do
        new_message.send(:ensure_in_reply_to)
        expect(new_message.content_attributes[:in_reply_to]).to eq(message.id)
      end
    end

    context 'when the referenced message is not found' do
      let(:content_attributes) { { in_reply_to: message.id + 1 } }
      let(:new_message) { build(:message, conversation: conversation, content_attributes: content_attributes) }

      it 'does not set in_reply_to_external_id' do
        new_message.send(:ensure_in_reply_to)
        expect(new_message.content_attributes[:in_reply_to_external_id]).to be_nil
      end
    end

    context 'when the source message is not found' do
      let(:content_attributes) { { in_reply_to_external_id: 'source-id-that-does-not-exist' } }
      let(:new_message) { build(:message, conversation: conversation, content_attributes: content_attributes) }

      it 'does not set in_reply_to' do
        new_message.send(:ensure_in_reply_to)
        expect(new_message.content_attributes[:in_reply_to]).to be_nil
      end
    end
  end

  describe '#content' do
    let(:conversation) { create(:conversation) }

    context 'when message is not input_csat' do
      let(:message) { create(:message, conversation: conversation, content_type: 'text', content: 'Regular message') }

      it 'returns original content' do
        expect(message.content).to eq('Regular message')
      end
    end

    context 'when message is input_csat' do
      let(:message) { create(:message, conversation: conversation, content_type: 'input_csat', content: 'Rate your experience') }

      context 'when inbox is web widget' do
        before do
          allow(message.inbox).to receive(:web_widget?).and_return(true)
        end

        it 'returns original content without survey URL' do
          expect(message.content).to eq('Rate your experience')
        end
      end

      context 'when inbox is not web widget' do
        before do
          allow(message.inbox).to receive(:web_widget?).and_return(false)
        end

        it 'returns only the stored content (clean for dashboard)' do
          expect(message.content).to eq('Rate your experience')
        end

        it 'returns only the base content without URL when survey_url stored separately' do
          message.content_attributes = { 'survey_url' => 'https://app.chatwoot.com/survey/responses/12345' }
          expect(message.content).to eq('Rate your experience')
        end
      end
    end
  end

  describe '#outgoing_content' do
    let(:conversation) { create(:conversation) }
    let(:message) { create(:message, conversation: conversation, content_type: 'text', content: 'Regular message') }

    it 'delegates to MessageContentPresenter' do
      presenter = instance_double(MessageContentPresenter)
      allow(MessageContentPresenter).to receive(:new).with(message).and_return(presenter)
      allow(presenter).to receive(:outgoing_content).and_return('Presented content')

      expect(message.outgoing_content).to eq('Presented content')
      expect(MessageContentPresenter).to have_received(:new).with(message)
      expect(presenter).to have_received(:outgoing_content)
    end
  end

  describe '#auto_reply_email?' do
    context 'when message is not an incoming email and inbox is not email' do
      let(:conversation) { create(:conversation) }
      let(:message) { create(:message, conversation: conversation, message_type: :outgoing) }

      it 'returns false' do
        expect(message.auto_reply_email?).to be false
      end
    end

    context 'when message is an incoming email' do
      let(:email_channel) { create(:channel_email) }
      let(:email_inbox) { create(:inbox, channel: email_channel) }
      let(:conversation) { create(:conversation, inbox: email_inbox) }

      it 'returns false when auto_reply is not set to true' do
        message = create(
          :message,
          conversation: conversation,
          message_type: :incoming,
          content_type: 'incoming_email',
          content_attributes: {}
        )
        expect(message.auto_reply_email?).to be false
      end

      it 'returns true when auto_reply is set to true' do
        message = create(
          :message,
          conversation: conversation,
          message_type: :incoming,
          content_type: 'incoming_email',
          content_attributes: { email: { auto_reply: true } }
        )
        expect(message.auto_reply_email?).to be true
      end
    end

    context 'when inbox is email' do
      let(:email_channel) { create(:channel_email) }
      let(:email_inbox) { create(:inbox, channel: email_channel) }
      let(:conversation) { create(:conversation, inbox: email_inbox) }

      it 'returns false when auto_reply is not set to true' do
        message = create(
          :message,
          conversation: conversation,
          message_type: :outgoing,
          content_attributes: {}
        )
        expect(message.auto_reply_email?).to be false
      end

      it 'returns true when auto_reply is set to true' do
        message = create(
          :message,
          conversation: conversation,
          message_type: :outgoing,
          content_attributes: { email: { auto_reply: true } }
        )
        expect(message.auto_reply_email?).to be true
      end
    end
  end

  describe '#should_index?' do
    let(:account) { create(:account) }
    let(:conversation) { create(:conversation, account: account) }
    let(:message) { create(:message, conversation: conversation, account: account) }

    before do
      allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(true)
      account.enable_features('advanced_search_indexing')
    end

    context 'when advanced search is not allowed globally' do
      before do
        allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(false)
      end

      it 'returns false' do
        expect(message.should_index?).to be false
      end
    end

    context 'when advanced search feature is not enabled for account on chatwoot cloud' do
      before do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        account.disable_features('advanced_search_indexing')
      end

      it 'returns false' do
        expect(message.should_index?).to be false
      end
    end

    context 'when advanced search feature is not enabled for account on self-hosted' do
      before do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)
        account.disable_features('advanced_search_indexing')
      end

      it 'returns true' do
        expect(message.should_index?).to be true
      end
    end

    context 'when message type is not incoming or outgoing' do
      before do
        message.message_type = 'activity'
      end

      it 'returns false' do
        expect(message.should_index?).to be false
      end
    end

    context 'when all conditions are met' do
      it 'returns true for incoming message' do
        message.message_type = 'incoming'
        expect(message.should_index?).to be true
      end

      it 'returns true for outgoing message' do
        message.message_type = 'outgoing'
        expect(message.should_index?).to be true
      end
    end
  end

  describe '#reindex_for_search callback' do
    let(:account) { create(:account) }
    let(:conversation) { create(:conversation, account: account) }

    before do
      allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(true)
      account.enable_features('advanced_search_indexing')
    end

    context 'when message should be indexed' do
      it 'calls reindex_for_search for incoming message on create' do
        message = build(:message, conversation: conversation, account: account, message_type: :incoming)
        expect(message).to receive(:reindex_for_search)
        message.save!
      end

      it 'calls reindex_for_search for outgoing message on update' do
        # rubocop:disable RSpec/AnyInstance
        allow_any_instance_of(described_class).to receive(:reindex_for_search).and_return(true)
        # rubocop:enable RSpec/AnyInstance
        message = create(:message, conversation: conversation, account: account, message_type: :outgoing)
        expect(message).to receive(:reindex_for_search).and_return(true)
        message.update!(content: 'Updated content')
      end
    end

    context 'when message should not be indexed' do
      it 'does not call reindex_for_search for activity message' do
        message = build(:message, conversation: conversation, account: account, message_type: :activity)
        expect(message).not_to receive(:reindex_for_search)
        message.save!
      end

      it 'does not call reindex_for_search for unpaid account on cloud' do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        account.disable_features('advanced_search_indexing')
        message = build(:message, conversation: conversation, account: account, message_type: :incoming)
        expect(message).not_to receive(:reindex_for_search)
        message.save!
      end

      it 'does not call reindex_for_search when advanced search is not allowed' do
        allow(ChatwootApp).to receive(:advanced_search_allowed?).and_return(false)
        message = build(:message, conversation: conversation, account: account, message_type: :incoming)
        expect(message).not_to receive(:reindex_for_search)
        message.save!
      end
    end
  end

  describe '#csat_survey_expired?' do
    let(:sent_at) { Time.zone.local(2026, 11, 1, 23, 0, 0) }
    let(:csat_message) { create(:message, content_type: 'input_csat', created_at: sent_at) }

    it 'accepts responses until exactly 14 elapsed days by default' do
      travel_to(sent_at + 14.days - 1.second) do
        expect(csat_message.csat_survey_expired?).to be(false)
      end
      travel_to(sent_at + 14.days) do
        expect(csat_message.csat_survey_expired?).to be(true)
      end
    end

    it 'uses the current inbox setting for outstanding surveys' do
      csat_message.inbox.update!(csat_config: { response_window_days: 1 })

      travel_to(sent_at + 24.hours) do
        expect(csat_message.csat_survey_expired?).to be(true)
        csat_message.inbox.update!(csat_config: { response_window_days: 2 })
        expect(csat_message.csat_survey_expired?).to be(false)
      end
    end

    it 'measures elapsed hours across daylight saving changes' do
      Time.use_zone('America/New_York') do
        csat_message.update!(created_at: Time.zone.local(2026, 3, 7, 12))
        csat_message.inbox.update!(csat_config: { response_window_days: 1 })

        travel_to(csat_message.created_at + 24.hours - 1.second) do
          expect(csat_message.csat_survey_expired?).to be(false)
        end
        travel_to(csat_message.created_at + 24.hours) do
          expect(csat_message.csat_survey_expired?).to be(true)
        end
      end
    end

    it 'is false for messages that are not CSAT surveys' do
      text_message = create(:message, content_type: 'text', created_at: sent_at)

      travel_to(sent_at + 30.days) do
        expect(text_message.csat_survey_expired?).to be(false)
      end
    end
  end
end
