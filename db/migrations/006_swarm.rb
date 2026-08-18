# frozen_string_literal: true

Sequel.migration do
  up do
    json_type = if DB.database_type == :postgres
                  :jsonb
                else
                  :json
                end

    create_table?(:swarm_agents) do
      String :id, primary_key: true, size: 64
      String :role, null: false
      String :team, null: false
      String :status, null: false, default: "idle"
      String :host, null: false, default: "localhost"
      Integer :pid, null: true
      DateTime :last_heartbeat, null: false
      DateTime :created_at, null: false
    end

    create_table?(:swarm_task_offers) do
      String :id, primary_key: true, size: 128
      String :mission_id, null: false
      String :step_id, null: false
      String :role, null: false
      String :status, null: false, default: "open"
      String :claimed_by, null: true, size: 64
      DateTime :claimed_at, null: true
      column :depends_on, json_type, null: false, default: "[]"
      column :payload, json_type, null: false, default: "{}"
      DateTime :created_at, null: false
      DateTime :updated_at, null: false
      unique %i[mission_id step_id]
    end
  end

  down do
    drop_table?(:swarm_task_offers)
    drop_table?(:swarm_agents)
  end
end
