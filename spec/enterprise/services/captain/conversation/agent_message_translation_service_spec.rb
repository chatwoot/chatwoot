require 'rails_helper'

RSpec.describe Captain::Conversation::AgentMessageTranslationService do
  let(:account) { create(:account, settings: { auto_translate: true }) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, additional_attributes: { 'conversation_language' => 'fr' }) }
  let(:message) do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: user, content: 'Hello there',
                     content_attributes: { translation_pending: true })
  end
  let(:llm_response) { { message: 'Bonjour' } }
  let(:llm_service) { instance_double(Captain::Llm::MessageTranslationService, perform: llm_response) }
  let(:detection) { instance_double(Captain::Llm::LanguageDetectionService, language: nil, failed?: false) }

  before do
    allow(Captain::Llm::MessageTranslationService).to receive(:new).and_return(llm_service)
    allow(Captain::Llm::LanguageDetectionService).to receive(:new).and_return(detection)
  end

  it 'stores the reply in the contact language and keeps the typed text under the agent locale' do
    user.update!(ui_settings: { locale: 'en' })

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Bonjour')
    expect(message.content_attributes).to eq(
      'translations' => { 'en' => 'Hello there' }, 'source_language' => 'fr', 'translation_provider' => 'captain'
    )
  end

  it 'keys the typed text by the language it was written in' do
    allow(detection).to receive(:language).and_return('pt_BR')

    described_class.new(message: message).perform

    expect(message.reload.translations).to eq('pt_BR' => 'Hello there')
  end

  it 'translates a template and keeps the original under the account locale' do
    template = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :template, content: 'Hello there',
                                content_attributes: { translation_pending: true })

    described_class.new(message: template).perform

    expect(template.reload.content).to eq('Bonjour')
    expect(template.translations).to eq('en' => 'Hello there')
  end

  it 'detects the conversation language from the contact message the first time a reply needs it' do
    fresh = create(:conversation, account: account, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: fresh, message_type: :incoming, content: 'Hola')
    greeting = create(:message, account: account, inbox: inbox, conversation: fresh, message_type: :template, content: 'Hello there',
                                content_attributes: { translation_pending: true })
    allow(detection).to receive(:language).and_return('es', nil)
    allow(llm_service).to receive(:perform).and_return(message: 'Hola')

    described_class.new(message: greeting).perform

    expect(fresh.reload.language).to eq('es')
    expect(greeting.reload.content).to eq('Hola')
    expect(Captain::Llm::MessageTranslationService).to have_received(:new).with(hash_including(target_language: 'es'))
  end

  it 'follows the contact when they switch language midway' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Guten Morgen',
                     content_attributes: { source_language: 'de' })
    switched = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Hallo')
    allow(detection).to receive(:language).and_return('de', nil)
    allow(llm_service).to receive(:perform).and_return(message: 'Guten Tag')

    described_class.new(message: message).perform

    expect(switched.reload.content_attributes['source_language']).to eq('de')
    expect(conversation.reload.language).to eq('de')
    expect(Captain::Llm::MessageTranslationService).to have_received(:new).with(hash_including(target_language: 'de'))
  end

  it 'keeps the conversation language when the latest contact message is a call' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Bonjour',
                     content_attributes: { source_language: 'fr' })
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'WhatsApp Call',
                     content_type: :voice_call)

    described_class.new(message: message).perform

    expect(conversation.reload.language).to eq('fr')
    expect(Captain::Llm::LanguageDetectionService).to have_received(:new).once
  end

  it 'does not detect a contact message again' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Bonjour',
                     content_attributes: { source_language: 'fr' })

    described_class.new(message: message).perform

    expect(Captain::Llm::LanguageDetectionService).to have_received(:new).once
  end

  it 'sends a reply already written in the contact language without calling the translator' do
    allow(detection).to receive(:language).and_return('fr')

    described_class.new(message: message).perform

    expect(Captain::Llm::MessageTranslationService).not_to have_received(:new)
    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq({})
  end

  it 'translates only the reply above the quoted history of an email and keeps the agent text as html' do
    email_inbox = create(:inbox, account: account, channel: create(:channel_email, account: account))
    email_conversation = create(:conversation, account: account, inbox: email_inbox, additional_attributes: { 'conversation_language' => 'fr' })
    email = create(:message, account: account, inbox: email_inbox, conversation: email_conversation, message_type: :outgoing, sender: user,
                             content: "Hello there\n\n> On Monday, Camille wrote:\n> Bonjour",
                             content_attributes: { translation_pending: true, email: { subject: 'Re: Commande' } })

    described_class.new(message: email).perform

    expect(Captain::Llm::MessageTranslationService).to have_received(:new).with(hash_including(text: 'Hello there'))
    expect(email.reload.content).to eq("Bonjour\n\n> On Monday, Camille wrote:\n> Bonjour")
    expect(email.translations.values.first).to include('<p>Hello there</p>').and include('<blockquote>')
    expect(email.content_attributes.dig('email', 'html_content', 'reply')).to include('<p>Bonjour</p>').and include('<blockquote>')
  end

  it 'translates a blockquote the agent wrote in an email along with the rest of the reply' do
    email_inbox = create(:inbox, account: account, channel: create(:channel_email, account: account))
    email_conversation = create(:conversation, account: account, inbox: email_inbox, additional_attributes: { 'conversation_language' => 'fr' })
    reply = "Here is our policy:\n\n> Returns accepted within 30 days.\n\nI have approved your refund."
    email = create(:message, account: account, inbox: email_inbox, conversation: email_conversation, message_type: :outgoing, sender: user,
                             content: reply, content_attributes: { translation_pending: true, email: { subject: 'Re: Commande' } })

    described_class.new(message: email).perform

    expect(Captain::Llm::MessageTranslationService).to have_received(:new).with(hash_including(text: reply))
  end

  it 'stores the rendered email html as plain strings so the update can be broadcast' do
    email_inbox = create(:inbox, account: account, channel: create(:channel_email, account: account))
    email_conversation = create(:conversation, account: account, inbox: email_inbox, additional_attributes: { 'conversation_language' => 'fr' })
    email = create(:message, account: account, inbox: email_inbox, conversation: email_conversation, message_type: :outgoing, sender: user,
                             content: 'Hello there', content_attributes: { translation_pending: true, email: { subject: 'Re: Commande' } })

    described_class.new(message: email).perform

    broadcast_attributes = email.previous_changes['content_attributes'].last
    expect(broadcast_attributes['translations'].values.first).to be_an_instance_of(String)
    expect(broadcast_attributes.dig('email', 'html_content', 'full')).to be_an_instance_of(String)
  end

  it 'translates a template in an email inbox, which has no email html to rebuild' do
    email_inbox = create(:inbox, account: account, channel: create(:channel_email, account: account))
    email_conversation = create(:conversation, account: account, inbox: email_inbox, additional_attributes: { 'conversation_language' => 'fr' })
    template = create(:message, account: account, inbox: email_inbox, conversation: email_conversation, message_type: :template,
                                content: 'Hello there', content_attributes: { translation_pending: true })

    described_class.new(message: template).perform

    expect(template.reload.content).to eq('Bonjour')
    expect(template.translations).to eq('en' => 'Hello there')
    expect(template.content_attributes['email']).to be_nil
  end

  it 'sends the reply as written and flags it when the translator fails' do
    allow(llm_service).to receive(:perform).and_return(error: 'quota')

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq('translation_failed' => true)
  end

  it 'flags a reply the translator hands back unchanged although it is in another language' do
    allow(llm_service).to receive(:perform).and_return(message: 'Hello there')
    allow(detection).to receive(:language).and_return('en')

    described_class.new(message: message).perform

    expect(message.reload.content_attributes).to eq('translation_failed' => true)
  end

  it 'sends the reply as written when the Google key is broken' do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, :google_translate, account: account)
    account.update!(translation_provider: 'google_translate')
    google = instance_double(Integrations::GoogleTranslate::ProcessorService)
    allow(google).to receive(:detect).and_raise(Signet::AuthorizationError, 'invalid_grant')
    allow(google).to receive(:translate).and_raise(OpenSSL::PKey::RSAError, 'Neither PUB key nor PRIV key')
    allow(Integrations::GoogleTranslate::ProcessorService).to receive(:new).and_return(google)
    expect(ChatwootExceptionTracker).not_to receive(:new)

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq('translation_failed' => true)
  end

  it 'sends the reply as written when a stored Google credential type is unsupported' do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    hook = create(:integrations_hook, :google_translate, account: account)
    hook.update_columns(settings: hook.settings.merge('credentials' => 'credentials.json')) # rubocop:disable Rails/SkipsModelValidations
    account.update!(translation_provider: 'google_translate')
    expect(Google::Cloud::Translate::V3::TranslationService::Client).not_to receive(:new)
    expect(ChatwootExceptionTracker).not_to receive(:new)

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq('translation_failed' => true)
  end

  it 'sends the reply as written and reports an error from Google that is not about the key' do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    create(:integrations_hook, :google_translate, account: account)
    account.update!(translation_provider: 'google_translate')
    google = instance_double(Integrations::GoogleTranslate::ProcessorService, detect: 'en')
    allow(google).to receive(:translate).and_raise(NoMethodError, "undefined method 'translated_text' for nil")
    allow(Integrations::GoogleTranslate::ProcessorService).to receive(:new).and_return(google)
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq('translation_failed' => true)
    expect(tracker).to have_received(:capture_exception)
  end

  context 'when the conversation has no language yet' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }

    before do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Hola, necesito ayuda')
    end

    it 'flags the reply when detecting the contact language fails' do
      allow(detection).to receive(:failed?).and_return(true)

      described_class.new(message: message).perform

      expect(message.reload.content).to eq('Hello there')
      expect(message.content_attributes).to eq('translation_failed' => true)
    end

    it 'sends the reply without a flag when the contact message is too short to tell its language' do
      described_class.new(message: message).perform

      expect(message.reload.content_attributes).to eq({})
    end
  end

  it 'sends the reply as written and reports the error when Captain raises' do
    allow(llm_service).to receive(:perform).and_raise(NoMethodError, "undefined method '[]' for nil")
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    described_class.new(message: message).perform

    expect(message.reload.content).to eq('Hello there')
    expect(message.content_attributes).to eq('translation_failed' => true)
    expect(tracker).to have_received(:capture_exception)
  end

  context 'when translating WhatsApp CTA URL messages' do
    let(:whatsapp_channel) do
      create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
    end
    let(:whatsapp_conversation) do
      create(:conversation, account: account, inbox: whatsapp_channel.inbox, additional_attributes: { 'conversation_language' => 'fr' })
    end

    it 'translates content and all user-visible whatsapp_cta_url fields while preserving url' do
      cta_msg = create(:message, account: account, inbox: whatsapp_channel.inbox, conversation: whatsapp_conversation,
                                 message_type: :outgoing, sender: user, content: 'See menu',
                                 content_attributes: {
                                   translation_pending: true,
                                   whatsapp_cta_url: {
                                     display_text: 'Open menu',
                                     url: 'https://example.com/menu',
                                     body: 'Check out our menu',
                                     header: 'Special Offers',
                                     footer: 'Limited time'
                                   }
                                 })
      translations_map = {
        'See menu' => 'Voir le menu',
        'Check out our menu' => 'Decouvrez notre menu',
        'Open menu' => 'Voir menu',
        'Special Offers' => 'Offres speciales',
        'Limited time' => 'Duree limitee'
      }
      allow(Captain::Llm::MessageTranslationService).to receive(:new) do |args|
        instance_double(Captain::Llm::MessageTranslationService, perform: { message: translations_map.fetch(args[:text]) })
      end

      described_class.new(message: cta_msg).perform

      expect(cta_msg.reload.content).to eq('Voir le menu')
      expect(cta_msg.content_attributes['whatsapp_cta_url']).to eq(
        'display_text' => 'Voir menu',
        'url' => 'https://example.com/menu',
        'body' => 'Decouvrez notre menu',
        'header' => 'Offres speciales',
        'footer' => 'Duree limitee'
      )
      expect(cta_msg.content_attributes).not_to have_key('translation_pending')
    end

    it 'marks translation_failed and clears translation_pending when translated CTA body exceeds 1024 characters' do
      cta_msg = create(:message, account: account, inbox: whatsapp_channel.inbox, conversation: whatsapp_conversation,
                                 message_type: :outgoing, sender: user, content: 'Short CTA text',
                                 content_attributes: {
                                   translation_pending: true,
                                   whatsapp_cta_url: {
                                     display_text: 'Menu',
                                     url: 'https://example.com/menu'
                                   }
                                 })
      allow(llm_service).to receive(:perform).and_return({ message: 'x' * 1025 }, { message: 'Menu' })

      described_class.new(message: cta_msg).perform

      expect(cta_msg.reload.content).to eq('Short CTA text')
      expect(cta_msg.content_attributes['translation_failed']).to be(true)
      expect(cta_msg.content_attributes).not_to have_key('translation_pending')
    end

    it 'marks translation_failed when translated display_text exceeds 20 characters' do
      cta_msg = create(:message, account: account, inbox: whatsapp_channel.inbox, conversation: whatsapp_conversation,
                                 message_type: :outgoing, sender: user, content: 'Short CTA text',
                                 content_attributes: {
                                   translation_pending: true,
                                   whatsapp_cta_url: {
                                     display_text: 'Open shop',
                                     url: 'https://example.com/shop'
                                   }
                                 })
      allow(llm_service).to receive(:perform).and_return({ message: 'Texte court' }, { message: 'Ouvrir toute la boutique' })

      described_class.new(message: cta_msg).perform

      expect(cta_msg.reload.content).to eq('Short CTA text')
      expect(cta_msg.content_attributes.dig('whatsapp_cta_url', 'display_text')).to eq('Open shop')
      expect(cta_msg.content_attributes['translation_failed']).to be(true)
      expect(cta_msg.content_attributes).not_to have_key('translation_pending')
    end

    it 'leaves message-level translation metadata untouched when only CTA fields needed translation' do
      cta_msg = create(:message, account: account, inbox: whatsapp_channel.inbox, conversation: whatsapp_conversation,
                                 message_type: :outgoing, sender: user, content: 'Voir le menu',
                                 content_attributes: {
                                   translation_pending: true,
                                   whatsapp_cta_url: {
                                     display_text: 'Open menu',
                                     url: 'https://example.com/menu',
                                     body: 'Check out our menu'
                                   }
                                 })
      allow(detection).to receive(:language).and_return('fr', 'en', 'en')
      allow(llm_service).to receive(:perform).and_return({ message: 'Decouvrez notre menu' }, { message: 'Voir menu' })

      described_class.new(message: cta_msg).perform

      expect(cta_msg.reload.content).to eq('Voir le menu')
      expect(cta_msg.translations).to be_nil
      expect(cta_msg.source_language).to be_nil
      expect(cta_msg.content_attributes['whatsapp_cta_url']).to include('body' => 'Decouvrez notre menu', 'display_text' => 'Voir menu')
    end

    it 'preserves reply translation when an invariant CTA label like Menu returns unchanged' do
      cta_msg = create(:message, account: account, inbox: whatsapp_channel.inbox, conversation: whatsapp_conversation,
                                 message_type: :outgoing, sender: user, content: 'Check out our menu',
                                 content_attributes: {
                                   translation_pending: true,
                                   whatsapp_cta_url: {
                                     display_text: 'Menu',
                                     url: 'https://example.com/menu'
                                   }
                                 })
      allow(detection).to receive(:language).and_return('en', 'en')
      allow(llm_service).to receive(:perform).and_return({ message: 'Decouvrez notre menu' }, { message: 'Menu' })

      described_class.new(message: cta_msg).perform

      expect(cta_msg.reload.content).to eq('Decouvrez notre menu')
      expect(cta_msg.content_attributes.dig('whatsapp_cta_url', 'display_text')).to eq('Menu')
      expect(cta_msg.content_attributes['translation_failed']).to be_nil
    end
  end
end
