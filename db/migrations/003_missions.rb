# frozen_string_literal: true

Sequel.migration do
  up do
    json_type = if DB.database_type == :postgres
                  :jsonb
                else
                  :json
                end

    create_table(:missions) do
      String :id, primary_key: true, size: 64
      String :team_id, null: false
      String :workflow_id, null: true
      String :objective, null: false, text: true
      String :status, null: false, default: "pending"
      column :constraints, json_type, null: false, default: "{}"
      column :inputs, json_type, null: false, default: "{}"
      DateTime :created_at, null: false, default: Sequel::CURRENT_TIMESTAMP
      DateTime :updated_at, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    create_table(:step_runs) do
      primary_key :id
      String :mission_id, null: false
      String :step_id, null: false
      String :step_type, null: false
      String :status, null: false, default: "pending"
      Integer :attempt, null: false, default: 0
      column :depends_on, json_type, null: false, default: "[]"
      column :payload, json_type, null: false, default: "{}"
      foreign_key [:mission_id], :missions, key: :id, on_delete: :cascade
      index %i[mission_id step_id], unique: true
    end

    create_table(:blackboard_entries) do
      primary_key :id
      String :mission_id, null: false
      String :section, null: false
      String :key, null: false
      column :value, json_type, null: false, default: "null"
      Integer :version, null: false, default: 1
      DateTime :updated_at, null: false, default: Sequel::CURRENT_TIMESTAMP
      foreign_key [:mission_id], :missions, key: :id, on_delete: :cascade
      index %i[mission_id section key], unique: true
    end

    create_table(:mission_checkpoints) do
      primary_key :id
      String :mission_id, null: false
      column :snapshot, json_type, null: false
      DateTime :created_at, null: false, default: Sequel::CURRENT_TIMESTAMP
      foreign_key [:mission_id], :missions, key: :id, on_delete: :cascade
      index :mission_id
    end
  end

  down do
    drop_table(:mission_checkpoints)
    drop_table(:blackboard_entries)
    drop_table(:step_runs)
    drop_table(:missions)
  end
end
