# frozen_string_literal: true

Sequel.migration do
  up do
    json_type = if DB.database_type == :postgres
                  :jsonb
                else
                  :json
                end

    create_table(:memories) do
      String :id, primary_key: true, size: 64
      String :scope, null: false
      String :scope_id, null: false
      String :cognitive_type, null: false
      String :kind, null: false
      String :content, null: false, text: true
      column :provenance, json_type, null: false, default: "{}"
      DateTime :created_at, null: false, default: Sequel::CURRENT_TIMESTAMP
      DateTime :updated_at, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    run "CREATE INDEX memories_scope ON memories(scope, scope_id)"

    if DB.database_type == :postgres
      run "CREATE INDEX memories_fts ON memories USING gin(to_tsvector('simple', content))"
    else
      run "CREATE INDEX memories_fts ON memories(content)"
    end
  end

  down do
    drop_table(:memories)
  end
end
