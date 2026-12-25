# The Vapi assistant for one call, built from the inbox's Captain assistant: its instructions, its model,
# and its tools, which Vapi runs by calling our webhook.
class Voice::Captain::AssistantConfig
  MAX_CALL_SECONDS = 30.minutes.to_i
  # Vapi's own voices an inbox can pick for Captain, all on Vapi Voices version 2
  VOICES = %w[Elliot Savannah Naina Sagar].freeze
  DEFAULT_VOICE = 'Elliot'.freeze
  # Vapi's denoisers drift on Twilio's bypass stream and stop passing the caller's audio to the transcriber
  DENOISING_OFF = { smartDenoisingPlan: { enabled: false }, fourierDenoisingPlan: { enabled: false } }.freeze
  # Spoken while a tool runs, so the caller doesn't sit in silence
  LOOKUP_PHRASES = [
    'Let me check that for you.',
    'Checking that for you.',
    'Let me look that up.',
    'Sure, let me find that.'
  ].freeze
  HANDOFF_PHRASE = 'Sure, connecting you to someone from our team now.'.freeze

  # time_zone is the inbox's, as in chat, so dates like "Thursday" resolve the way the business means them
  pattr_initialize [:assistant!, :voice!, :caller_number!, :time_zone!]

  def to_h
    {
      name: assistant.name.truncate(40),
      firstMessage: first_message,
      model: model,
      transcriber: transcriber,
      voice: { provider: 'vapi', voiceId: voice, version: 2 },
      server: server,
      serverMessages: ['end-of-call-report'],
      analysisPlan: { summaryPrompt: summary_prompt },
      backgroundSpeechDenoisingPlan: DENOISING_OFF,
      # Vapi plays office ambience behind phone calls unless this is off
      backgroundSound: 'off',
      maxDurationSeconds: MAX_CALL_SECONDS
    }
  end

  private

  def model
    {
      provider: 'openai',
      model: assistant.agent_model,
      temperature: assistant.temperature.presence&.to_f || Concerns::Agentable::DEFAULT_TEMPERATURE,
      messages: [{ role: 'system', content: system_prompt }],
      tools: tools,
      # Vapi asks our webhook for matching FAQs before each reply, instead of the model calling faq_lookup
      knowledgeBase: { provider: 'custom-knowledge-base', server: server }
    }
  end

  def first_message
    "Hi, you're speaking with #{assistant.name}, an AI assistant for #{product_name}. How can I help you today?"
  end

  # Nova-3 takes keyterms, so names a phone line garbles (Chatwoot heard as "Chatto's") are transcribed correctly
  def transcriber
    { provider: 'deepgram', model: 'nova-3', keyterm: [product_name, assistant.name].uniq }
  end

  def product_name
    assistant.config['product_name'].presence || assistant.account.name
  end

  # The same prompt Captain uses in chat, with a phone call section on top of it
  def system_prompt
    ::Captain::PromptRenderer.render('assistant', prompt_context)
  end

  def prompt_context
    assistant.prompt_context.merge(
      product_name: product_name,
      # Calls have no citation links, and scenario agents only run in chat
      citation_enabled: false,
      scenarios: [],
      current_time: current_time,
      phone_call: { caller_number: caller_number, product_name: product_name }
    )
  end

  def current_time
    zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    # The IANA name goes along with the time, since tools like scheduling APIs take a time zone in that form
    "#{Time.current.in_time_zone(zone).strftime('%A, %B %d, %Y %I:%M %p %Z')} (#{zone.tzinfo.name})"
  end

  def summary_prompt
    'Summarize this support call in two or three sentences for the agent who reads it next: ' \
      'what the caller wanted, what was answered, and anything still open.'
  end

  # FAQs come from the knowledge base, so faq_lookup is left out
  def tools
    call_tools = assistant.agent.tools.reject { |tool| tool.is_a?(::Captain::Tools::FaqLookupTool) }
    call_tools.map { |tool| function_tool(tool) } + [{ type: 'endCall' }]
  end

  def function_tool(tool)
    {
      type: 'function',
      function: {
        name: tool.name,
        description: tool.description,
        # RubyLLM puts OpenAI's function-level `strict` flag inside the schema, and Vapi rejects it there
        parameters: tool.parameters_schema.to_h.except('strict', :strict)
      },
      server: server,
      messages: request_start_messages(tool)
    }
  end

  # Vapi picks one of several request-start messages each time, so the caller doesn't hear the same line before every answer
  def request_start_messages(tool)
    phrases = tool.is_a?(::Captain::Tools::HandoffTool) ? [HANDOFF_PHRASE] : LOOKUP_PHRASES
    phrases.map { |phrase| { type: 'request-start', content: phrase } }
  end

  # Vapi doesn't attach stored credentials to a server URL sent in the request, so the secret goes in the headers
  def server
    {
      url: Rails.application.routes.url_helpers.vapi_webhook_url,
      headers: { Voice::Captain::WebhookAuth::HEADER => Voice::Captain::VapiConfig.webhook_secret }
    }
  end
end
