class AddTraceIdToAgentSessions < ActiveRecord::Migration[8.0]
  def change
    add_column :agent_sessions, :trace_id, :string
  end
end
