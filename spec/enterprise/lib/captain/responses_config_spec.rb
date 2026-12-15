require 'rails_helper'

RSpec.describe Captain::ResponsesConfig do
  let(:lookup_tool) do
    stub_const('LookupTool', Class.new(RubyLLM::Tool) do
      description 'Look up an answer'
      parameter :query, type: 'string'

      def execute(query:)
        query
      end
    end)
  end

  let(:context) { RubyLLM.context { |config| config.openai_api_key = 'test-key' } }

  feature_efforts = {
    'assistant' => { 'gpt-5.1' => 'none', 'gpt-5.2' => 'none' },
    'copilot_workflows' => { 'gpt-5.1' => 'none', 'gpt-5.2' => 'none' }
  }
  feature_efforts.each do |feature, efforts|
    efforts.each do |model, effort|
      it "renders #{feature} tool requests for #{model} with #{effort} reasoning" do
        options = described_class.options(model: model, temperature: 0.7, feature: feature, account: nil)
        chat = context.chat(model: model, protocol: options.fetch(:protocol))
        chat.with_temperature(options[:temperature]).with_thinking(**options.fetch(:thinking)).with_tools(lookup_tool)
        chat.with_provider_options(text: { format: { type: 'json_object' } })
        chat.add_message(role: :user, content: 'Look up the answer')

        payload = chat.render

        expect(payload).to include(model: model, reasoning: include(effort: effort), text: { format: { type: 'json_object' } })
        expect(payload[:tools]).to include(include(type: 'function', name: 'lookup'))
        expect(described_class.metadata(chat, protocol: options[:protocol])).to eq(api_protocol: :responses, reasoning_effort: effort.to_sym)
        if options[:temperature]
          expect(payload[:temperature]).to eq(options[:temperature])
        else
          expect(payload).not_to have_key(:temperature)
        end
      end
    end
  end

  it 'keeps custom endpoints on their existing protocol, without reasoning or a temperature the model would reject' do
    InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT').update!(value: 'https://custom.example')

    expect(described_class.options(model: 'gpt-6-luna', temperature: 0.7, feature: 'copilot_workflows', account: nil)).to eq(temperature: nil)
    expect(described_class.options(model: 'gpt-5.2', temperature: 0.7, feature: 'copilot_workflows', account: nil)).to eq(temperature: 0.7)
    expect(described_class.options(model: 'gpt-6.1-sol', temperature: 0.7, feature: 'copilot_workflows', account: nil)).to eq(temperature: nil)
  end

  it 'sends the feature effort to another provider in that provider\'s request format' do
    context.config.anthropic_api_key = 'test-key'
    options = described_class.options(model: 'anthropic:claude-haiku-5-5', temperature: 0.7, feature: 'document_faq_generation', account: nil)
    chat = context.chat(**Llm::Models.chat_arguments('anthropic:claude-haiku-5-5')).with_thinking(**options.fetch(:thinking))
    chat.add_message(role: :user, content: 'Generate FAQs')

    expect(options).to eq(temperature: nil, thinking: { effort: :medium })
    expect(chat.render).to include(output_config: { effort: 'medium' })
    expect(described_class.metadata(chat)).to eq(reasoning_effort: :medium)
    expect(described_class.request_metadata(model: 'anthropic:claude-haiku-5-5', feature: 'document_faq_generation', account: nil))
      .to eq(reasoning_effort: :medium)
  end

  it 'leaves out an effort the other provider\'s model does not accept' do
    options = described_class.options(model: 'anthropic:claude-haiku-5-5', temperature: 0.7, feature: 'assistant', account: nil)

    expect(options).not_to have_key(:thinking)
  end

  it 'sends the account\'s reasoning effort and leaves out the temperature that effort rejects' do
    account = create(:account, captain_reasoning_efforts: { 'assistant' => 'high' })

    expect(described_class.options(model: 'gpt-5.2', temperature: 0.7, feature: 'assistant', account: account))
      .to eq(temperature: nil, protocol: :responses, thinking: { effort: :high })
    expect(described_class.options(model: 'gpt-5.2', temperature: 0.7, feature: 'assistant', account: nil))
      .to include(temperature: 0.7, thinking: { effort: :none })
  end

  it 'reports Chat Completions and omits effort when thinking is not configured' do
    context.config.openai_protocol = :chat_completions
    chat = context.chat(model: 'gpt-6-luna')

    expect(described_class.metadata(chat)).to eq(api_protocol: :chat_completions)
  end

  describe '.json_format_options' do
    it 'wraps formats for Responses' do
      format = { type: 'json_schema', name: 'answer', schema: { type: 'object' }, strict: false }

      expect(described_class.json_format_options(protocol: :responses, format: format)).to eq(text: { format: format })
    end

    it 'wraps formats for Chat Completions' do
      expect(described_class.json_format_options(protocol: nil)).to eq(response_format: { type: 'json_object' })
    end
  end

  %w[low high].each do |effort|
    it "applies configured #{effort} effort and omits temperature" do
      allow(Llm::Models).to receive(:features).and_return(Llm::Models.features.deep_merge('assistant' => { 'reasoning_effort' => effort }))
      options = described_class.options(model: 'gpt-5.2', temperature: 0.7, account: nil)
      chat = context.chat(model: 'gpt-5.2', protocol: options[:protocol]).with_temperature(options[:temperature])
      chat.with_thinking(**options[:thinking])
      chat.add_message(role: :user, content: 'Hello')

      expect(chat.render).to include(reasoning: include(effort: effort))
      expect(chat.render).not_to have_key(:temperature)
      expect(described_class.metadata(chat, protocol: options[:protocol])).to eq(api_protocol: :responses, reasoning_effort: effort.to_sym)
    end
  end
end
