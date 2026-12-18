# Finds the assistant's FAQs that match what the caller just said. Vapi asks for them before each reply,
# so Captain answers in one model call instead of calling a lookup tool and then thinking again.
class Voice::Captain::KnowledgeBaseSearch
  MAX_DOCUMENTS = 3

  # messages are the call so far, in OpenAI's format, as Vapi sends them
  pattr_initialize [:session!, :messages!]

  def documents
    query = last_caller_message
    return [] if query.blank?

    responses = session.assistant.responses.approved.search(query, account_id: session.account_id).first(MAX_DOCUMENTS)
    responses.map { |response| document(response) }
  end

  private

  def last_caller_message
    Array(messages).reverse.find { |message| message['role'] == 'user' }&.dig('content')
  end

  def document(response)
    {
      content: "Question: #{response.question}\nAnswer: #{response.answer}",
      similarity: (1 - response.neighbor_distance).round(4)
    }
  end
end
