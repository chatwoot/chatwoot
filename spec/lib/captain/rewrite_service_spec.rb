require 'rails_helper'

RSpec.describe Captain::RewriteService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:content) { 'I need help with my order' }
  let(:operation) { 'fix_spelling_grammar' }
  let(:service) { described_class.new(account: account, content: content, operation: operation, conversation_display_id: conversation.display_id) }
  let(:mock_chat) { instance_double(RubyLLM::Chat) }
  let(:mock_context) { instance_double(RubyLLM::Context, chat: mock_chat) }
  let(:mock_response) { instance_double(RubyLLM::Message, content: 'Rewritten text', tokens: RubyLLM::Tokens.new(input: 10, output: 5)) }

  before do
    InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_API_KEY').update!(value: 'test-key')
    allow(Llm::Config).to receive(:with_api_key).and_yield(mock_context)
    allow(mock_chat).to receive(:with_instructions)
    allow(mock_chat).to receive(:with_thinking).and_return(mock_chat)
    allow(mock_chat).to receive(:ask).and_return(mock_response)
    # Stub captain enabled check to allow specs to test base functionality
    # without enterprise module interference
    allow(account).to receive(:feature_enabled?).and_call_original
    allow(account).to receive(:feature_enabled?).with('captain_tasks').and_return(true)
  end

  describe '#perform with fix_spelling_grammar operation' do
    let(:operation) { 'fix_spelling_grammar' }

    it 'uses fix_spelling_grammar prompt' do
      expect(service).to receive(:prompt_from_file).with('fix_spelling_grammar').and_return('Fix errors')

      expect(service).to receive(:make_api_call) do |args|
        expect(args[:feature]).to eq('editor')
        expect(args[:messages][0][:content]).to eq('Fix errors')
        expect(args[:messages][1][:content]).to eq(content)
        { message: 'Fixed' }
      end

      service.perform
    end
  end

  describe 'tone rewrite methods' do
    let(:tone_prompt_template) { 'Rewrite in {{ tone }} tone' }

    before do
      allow(service).to receive(:prompt_from_file).with('tone_rewrite').and_return(tone_prompt_template)
    end

    describe '#perform with casual operation' do
      let(:operation) { 'casual' }

      it 'uses casual tone' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to eq('Rewrite in casual tone')
          { message: 'Hey, need help?' }
        end

        service.perform
      end
    end

    describe '#perform with professional operation' do
      let(:operation) { 'professional' }

      it 'uses professional tone' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to eq('Rewrite in professional tone')
          { message: 'Professional text' }
        end

        service.perform
      end
    end

    describe '#perform with friendly operation' do
      let(:operation) { 'friendly' }

      it 'uses friendly tone' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to eq('Rewrite in friendly tone')
          { message: 'Friendly text' }
        end

        service.perform
      end
    end

    describe '#perform with confident operation' do
      let(:operation) { 'confident' }

      it 'uses confident tone' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to eq('Rewrite in confident tone')
          { message: 'Confident text' }
        end

        service.perform
      end
    end

    describe '#perform with straightforward operation' do
      let(:operation) { 'straightforward' }

      it 'uses straightforward tone' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to eq('Rewrite in straightforward tone')
          { message: 'Straightforward text' }
        end

        service.perform
      end
    end
  end

  describe '#perform with improve operation' do
    let(:operation) { 'improve' }
    let(:improve_template) { 'Context: {{ conversation_context }}\nDraft: {{ draft_message }}' }

    before do
      create(:message, conversation: conversation, message_type: :incoming, content: 'Customer message')
      allow(service).to receive(:prompt_from_file).with('improve').and_return(improve_template)
    end

    it 'uses conversation context and draft message with Liquid template' do
      expect(service).to receive(:make_api_call) do |args|
        expect(args[:feature]).to eq('editor')
        system_content = args[:messages][0][:content]

        expect(system_content).to include('Context:')
        expect(system_content).to include('Draft: I need help with my order')
        expect(args[:messages][1][:content]).to eq(content)
        { message: 'Improved text' }
      end

      service.perform
    end

    it 'returns formatted response' do
      result = service.perform

      expect(result[:message]).to eq('Rewritten text')
    end

    context 'when the model changes a URL' do
      let(:content) do
        'Read <https://chatwoot.com/articles/purchasing-a-paid-self_hosted-license-a-step_by_step-guide>'
      end
      let(:mock_response) do
        instance_double(RubyLLM::Message, content: 'Please read <__CHATWOOT_URL_0__>', tokens: RubyLLM::Tokens.new(input: 10, output: 5))
      end

      it 'restores the original URL' do
        expect(mock_chat).to receive(:ask).with('Read <__CHATWOOT_URL_0__>').and_return(mock_response)

        result = service.perform

        expect(result[:message]).to eq(
          'Please read <https://chatwoot.com/articles/purchasing-a-paid-self_hosted-license-a-step_by_step-guide>'
        )
        expect(result[:follow_up_context][:original_context]).to eq(content)
        expect(result[:follow_up_context][:last_response]).to eq(result[:message])
      end
    end

    context 'when the model reorders URLs' do
      let(:content) { 'Read [billing](https://chatwoot.com/billing) then [support](https://chatwoot.com/support)' }
      let(:mock_response) do
        instance_double(RubyLLM::Message, content: 'Read [support](__CHATWOOT_URL_1__) then [billing](__CHATWOOT_URL_0__)',
                                          tokens: RubyLLM::Tokens.new(input: 10, output: 5))
      end

      it 'keeps each link with its label' do
        expect(service.perform[:message]).to eq(
          'Read [support](https://chatwoot.com/support) then [billing](https://chatwoot.com/billing)'
        )
      end
    end

    context 'when the model removes a URL' do
      let(:content) { 'Read https://chatwoot.com/guide for help' }

      it 'returns the original content' do
        result = service.perform

        expect(result[:message]).to eq(content)
        expect(result[:follow_up_context][:original_context]).to eq(content)
        expect(result[:follow_up_context][:last_response]).to eq(content)
      end
    end

    context 'when the model replaces a repeated URL with link text' do
      let(:content) { 'See [https://chatwoot.com/pricing](https://chatwoot.com/pricing)' }
      let(:mock_response) do
        instance_double(RubyLLM::Message, content: 'See our [pricing page](__CHATWOOT_URL_0__)', tokens: RubyLLM::Tokens.new(input: 10, output: 5))
      end

      it 'keeps the rewrite' do
        expect(service.perform[:message]).to eq('See our [pricing page](https://chatwoot.com/pricing)')
      end
    end

    context 'when the conversation contains a URL' do
      before do
        create(:message, conversation: conversation, message_type: :incoming, content: 'I am on https://customer.test/a_b')
      end

      it 'leaves the messages and the rewrite alone when the draft has no URL' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to include('https://customer.test/a_b')
          expect(args[:messages][0][:content]).not_to include('__CHATWOOT_URL_')
          { message: 'Improved text' }
        end

        expect(service.perform[:message]).to eq('Improved text')
      end

      context 'when the draft has its own URL' do
        let(:content) { 'Read https://chatwoot.com/guide' }

        it 'protects only the draft URL' do
          expect(service).to receive(:make_api_call) do |args|
            expect(args[:messages][0][:content]).to include('https://customer.test/a_b', 'Draft: Read __CHATWOOT_URL_0__')
            expect(args[:messages][1][:content]).to eq('Read __CHATWOOT_URL_0__')
            { message: 'Please read __CHATWOOT_URL_0__' }
          end

          expect(service.perform[:message]).to eq('Please read https://chatwoot.com/guide')
        end
      end
    end

    context 'when the URL contains parentheses' do
      let(:content) { '![](https://chatwoot.com/logo%20(1).png) (see https://chatwoot.com/guide)' }

      it 'protects the whole URL and leaves the surrounding parentheses' do
        expect(mock_chat).to receive(:ask).with('![](__CHATWOOT_URL_0__) (see __CHATWOOT_URL_1__)').and_return(mock_response)

        service.perform
      end
    end

    context 'when formatting or punctuation touches the URL' do
      let(:content) { "**https://chatwoot.com/a_b**, HTTPS://chatwoot.com/c_d\\\nhttps://chatwoot.com/уход." }

      it 'keeps those characters outside the placeholder' do
        expect(mock_chat).to receive(:ask)
          .with("**__CHATWOOT_URL_0__**, __CHATWOOT_URL_1__\\\n__CHATWOOT_URL_2__.")
          .and_return(mock_response)

        service.perform
      end
    end

    context 'with the improve prompt file' do
      before do
        allow(service).to receive(:prompt_from_file).with('improve').and_call_original
      end

      it 'tells the model which formatting the conversation channel can send' do
        expect(service).to receive(:make_api_call) do |args|
          expect(args[:messages][0][:content]).to include('- Format with only bold, italic, inline code, links, strikethrough,')
          { message: 'Improved text' }
        end

        service.perform
      end

      context 'when the draft is a private note on a plain text channel' do
        let(:inbox) { create(:channel_sms, account: account).inbox }
        let(:service) do
          described_class.new(account: account, content: content, operation: operation, conversation_display_id: conversation.display_id,
                              private_note: true)
        end

        it 'tells the model the private note formats instead' do
          expect(service).to receive(:make_api_call) do |args|
            expect(args[:messages][0][:content]).to include('- Format with only bold, italic, inline code, links, strikethrough,')
            { message: 'Improved text' }
          end

          service.perform
        end
      end
    end
  end

  describe '#perform with invalid operation' do
    it 'raises ArgumentError for unknown operation' do
      invalid_service = described_class.new(
        account: account,
        content: content,
        operation: 'invalid_operation',
        conversation_display_id: conversation.display_id
      )

      expect { invalid_service.perform }.to raise_error(ArgumentError, /Invalid operation/)
    end

    it 'prevents method injection attacks' do
      dangerous_service = described_class.new(
        account: account,
        content: content,
        operation: 'perform',
        conversation_display_id: conversation.display_id
      )

      expect { dangerous_service.perform }.to raise_error(ArgumentError, /Invalid operation/)
    end
  end
end
