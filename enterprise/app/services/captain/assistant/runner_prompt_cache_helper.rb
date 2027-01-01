module Captain::Assistant::RunnerPromptCacheHelper
  # The heading of snippets/current_time.liquid. Everything above it is the same in every conversation with an agent.
  PER_REQUEST_HEADING = "# Current Time\n".freeze

  private

  # GPT-6 models reuse a cached prompt only up to the end of a message or an explicit breakpoint. The instructions are a
  # single message with the current time inside, so without a breakpoint they are never reused in another conversation.
  # Older models find the longest shared prefix on their own and reject breakpoints.
  def add_prompt_cache_callback(runner)
    runner.on_chat_created do |chat, _agent_name, model, _context_wrapper, *options|
      _temperature, protocol = options
      next unless protocol == :responses && Llm::Models.model_config(model)&.dig('prompt_cache_breakpoints')

      mark_static_instructions(chat)
    end
  end

  def mark_static_instructions(chat)
    system_messages, conversation = chat.messages.partition { |message| message.role == :system }
    static, heading, per_request = system_messages.first&.content.to_s.partition(PER_REQUEST_HEADING)
    return if heading.empty?

    chat.messages = [
      { role: :system, content: static, cache_until_here: true },
      { role: :system, content: "#{heading}#{per_request}" },
      *conversation
    ]
  end
end
