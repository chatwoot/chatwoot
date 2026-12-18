require 'rails_helper'

RSpec.describe Voice::Captain::AssistantConfig do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'product_name' => 'Acme' }) }
  let(:voice) { 'Elliot' }
  let(:time_zone) { 'UTC' }
  let(:config) do
    described_class.new(assistant: assistant, voice: voice, caller_number: '+14155550123', time_zone: time_zone).to_h
  end
  let(:tools) { config.dig(:model, :tools) }
  let(:system_prompt) { config.dig(:model, :messages, 0, :content) }

  before { create(:installation_config, name: 'CAPTAIN_VAPI_WEBHOOK_SECRET', value: 'hook-secret') }

  it 'sends tool schemas without the strict flag Vapi rejects' do
    handoff = tools.find { |tool| tool.dig(:function, :name) == 'captain--tools--handoff' }

    expect(handoff.dig(:function, :parameters).keys.map(&:to_s)).to contain_exactly('type', 'properties', 'required', 'additionalProperties')
    expect(tools).to include({ type: 'endCall' })
  end

  it 'gives FAQs through the knowledge base instead of the faq_lookup tool' do
    expect(tools.map { |tool| tool.dig(:function, :name) }).not_to include('captain--tools--faq_lookup')
    expect(config.dig(:model, :knowledgeBase)).to eq(
      provider: 'custom-knowledge-base',
      server: { url: Rails.application.routes.url_helpers.vapi_webhook_url, headers: { 'X-Chatwoot-Vapi-Secret' => 'hook-secret' } }
    )
  end

  it 'varies what Captain says while a custom tool runs' do
    custom_tool = create(:captain_custom_tool, account: account, assistant: assistant)
    tool = tools.find { |item| item.dig(:function, :name) == custom_tool.slug }

    expect(tool[:messages]).to eq(described_class::LOOKUP_PHRASES.map { |phrase| { type: 'request-start', content: phrase } })
  end

  it 'tells the caller they are being connected when Captain hands off' do
    handoff = tools.find { |tool| tool.dig(:function, :name) == 'captain--tools--handoff' }

    expect(handoff[:messages]).to eq([{ type: 'request-start', content: described_class::HANDOFF_PHRASE }])
  end

  describe 'the system prompt' do
    let(:time_zone) { 'Asia/Kolkata' }

    it 'uses the chat prompt, so Captain stays on the product' do
      expect(system_prompt).to include('You will not answer anything about other products or events outside of the product Acme')
      expect(system_prompt).to include('# Core Rules', '# Human Handoff Protocol')
    end

    it 'adds the phone call rules last, so they win over the chat rules' do
      expect(system_prompt).to include('# Phone Call', 'say goodbye and end the call')
      expect(system_prompt.index('# Phone Call')).to be > system_prompt.index('# Human Handoff Protocol')
    end

    it 'leaves out citations and scenarios, which calls do not support' do
      assistant.update!(config: assistant.config.merge('feature_citation' => true))
      create(:captain_scenario, assistant: assistant, account: account)

      expect(system_prompt).not_to include('# Citations')
      expect(system_prompt).not_to include('handoff_to_')
    end

    it 'gives the current time in the inbox time zone' do
      travel_to Time.utc(2026, 11, 26, 20, 0) do
        expect(system_prompt).to include('Current time: Friday, November 27, 2026 01:30 AM IST (Asia/Kolkata)')
      end
    end

    it "gives the caller's number for tools that need it" do
      expect(system_prompt).to include('The caller is calling from +14155550123')
    end

    it 'asks the caller to repeat instead of handing off when it cannot understand them' do
      expect(system_prompt).to include('A word that sounds close to Acme most likely is Acme.')
      expect(system_prompt).to include('Never hand off because you could not understand the caller.')
    end

    it 'offers a person and waits for a yes before handing off' do
      expect(system_prompt).to include('call the handoff tool only after they say yes or when they ask for a person themselves')
    end

    it 'answers from the given FAQs briefly instead of reading them out' do
      expect(system_prompt).to include('They are verified, so answer from them', 'Never read one out in full.', 'about 40 words')
    end
  end

  it 'tells the transcriber the product and assistant names, so they are not misheard' do
    expect(config[:transcriber]).to eq(provider: 'deepgram', model: 'nova-3', keyterm: ['Acme', assistant.name])
  end

  it 'turns off background speech denoising' do
    expect(config[:backgroundSpeechDenoisingPlan]).to eq(smartDenoisingPlan: { enabled: false }, fourierDenoisingPlan: { enabled: false })
  end

  context 'with another voice chosen' do
    let(:voice) { 'Naina' }

    it 'speaks with that Vapi voice' do
      expect(config[:voice]).to eq(provider: 'vapi', voiceId: 'Naina', version: 2)
    end
  end

  it 'turns off the background office sound' do
    expect(config[:backgroundSound]).to eq('off')
  end

  it 'sends the webhook secret with every tool and the call report' do
    expect(config.dig(:server, :headers)).to eq(Voice::Captain::WebhookAuth::HEADER => 'hook-secret')
    expect(tools.first.dig(:server, :headers)).to eq(Voice::Captain::WebhookAuth::HEADER => 'hook-secret')
  end
end
