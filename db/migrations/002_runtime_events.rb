# frozen_string_literal: true

Sequel.migration do
  up do
    json_type = if DB.database_type == :postgres
                  :jsonb
                else
                  :json
                end

    create_table(:runtime_events) do
      primary_key :id
      String :session_id, null: false, size: 36
      String :turn_id, null: false, size: 36
      String :kind, null: false, text: true
      column :payload, json_type, null: false, default: "{}"
      DateTime :occurred_at, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    add_index :runtime_events, %i[session_id occurred_at], name: :idx_runtime_events_session
  end

  down do
    drop_table(:runtime_events)
  end
end
