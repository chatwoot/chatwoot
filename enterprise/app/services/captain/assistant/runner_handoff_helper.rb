module Captain::Assistant::RunnerHandoffHelper
  private

  def configure_runner_handoffs(runner, main_agent)
    runner
      .on_agent_handoff do |from_agent, _to_agent, _reason, context_wrapper|
        context_wrapper.context[:last_handoff_from] = from_agent
      end
      .configure_handoffs(
        description: ->(target_agent) { captain_handoff_description(target_agent) },
        result_message: ->(source_agent, target_agent) { captain_handoff_result_message(source_agent, target_agent) },
        enabled: lambda { |source_agent, target_agent, context_wrapper|
          captain_handoff_enabled?(source_agent, target_agent, context_wrapper, main_agent)
        }
      )
  end

  def captain_handoff_description(target_agent)
    "Pass the conversation to the AI agent #{target_agent.name}. This is an internal step, and no person is involved."
  end

  def captain_handoff_result_message(source_agent, target_agent)
    handover = if source_agent
                 "#{source_agent.name} handed this conversation to #{target_agent.name}."
               else
                 "This conversation was handed to #{target_agent.name}."
               end

    "#{handover} No person has joined the conversation. #{target_agent.name} must now reply to the customer, " \
      'or bring in a person with a tool if one is needed. ' \
      "Pass the conversation to another AI agent only if the request clearly belongs to that agent's role."
  end

  # When a scenario returns the conversation to the main assistant, hide the route straight back
  # to that scenario for the rest of this turn. Scenarios keep their route back to the main assistant.
  def captain_handoff_enabled?(source_agent, target_agent, context_wrapper, main_agent)
    return true unless source_agent.name == main_agent.name

    context_wrapper.context[:last_handoff_from] != target_agent.name
  end
end
