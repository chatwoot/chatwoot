class Captain::Copilot::TurnResponseSchema < Schematist::Schema
  string :reasoning, description: 'A short note on how you reached the answer.'
  string :content, description: 'The answer for the agent, in Markdown.'
  boolean :reply_suggestion, description: 'True only when content is a reply the agent asked you to draft for a customer.'
end
