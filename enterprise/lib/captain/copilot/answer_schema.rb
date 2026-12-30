# The final answer of a Copilot turn, matching the keys the copilot_workflows prompt asks for.
class Captain::Copilot::AnswerSchema < Schematist::Schema
  string :reasoning
  string :content
  boolean :reply_suggestion
end
