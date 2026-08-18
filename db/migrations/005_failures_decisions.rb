# frozen_string_literal: true

Sequel.migration do
  up do
    json_type = DB.database_type == :postgres ? :jsonb : :json

    create_table(:failure_records) do
      String :id, primary_key: true, size: 64
      String :project_id, null: false
      String :task_id, null: false
      String :attempt_id, null: false
      String :root_cause, text: true
      String :fix_applied, text: true
      String :preventive_rule, text: true
      String :status, null: false, default: "open"
      column :metadata, json_type, null: false, default: "{}"
      DateTime :created_at, null: false, default: Sequel::CURRENT_TIMESTAMP
      DateTime :updated_at, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    run "CREATE INDEX failure_records_project ON failure_records(project_id, status)"

    create_table(:decisions) do
      String :id, primary_key: true, size: 64
      String :project_id, null: false
      String :summary, null: false, text: true
      column :chosen, json_type, null: false, default: "{}"
      column :rejected, json_type, null: false, default: "[]"
      String :rationale, text: true
      String :author
      String :superseded_by, size: 64
      DateTime :created_at, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    run "CREATE INDEX decisions_project ON decisions(project_id, created_at)"

    if DB.database_type == :postgres
      run "CREATE INDEX decisions_fts ON decisions USING gin(to_tsvector('simple', summary || ' ' || coalesce(rationale, '')))"
    else
      run "CREATE INDEX decisions_fts ON decisions(summary, rationale)"
    end
  end

  down do
    drop_table(:decisions)
    drop_table(:failure_records)
  end
end
