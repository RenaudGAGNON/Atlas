# frozen_string_literal: true

Sequel.migration do
  up do
    cols = schema(:memories).map(&:first)

    alter_table(:memories) do
      add_column :status, String, null: false, default: "active" unless cols.include?(:status)
      add_column :access_count, Integer, null: false, default: 0 unless cols.include?(:access_count)
      add_column :last_accessed_at, DateTime, null: true unless cols.include?(:last_accessed_at)
      add_column :expires_at, DateTime, null: true unless cols.include?(:expires_at)
      add_column :importance_score, Float, null: false, default: 0.5 unless cols.include?(:importance_score)
    end

    run "CREATE INDEX IF NOT EXISTS memories_status_scope ON memories(status, scope, scope_id)"
    run "CREATE INDEX IF NOT EXISTS memories_expires_at ON memories(expires_at)"
  end

  down do
    run "DROP INDEX IF EXISTS memories_expires_at"
    run "DROP INDEX IF EXISTS memories_status_scope"

    cols = schema(:memories).map(&:first)
    alter_table(:memories) do
      drop_column :importance_score if cols.include?(:importance_score)
      drop_column :expires_at if cols.include?(:expires_at)
      drop_column :last_accessed_at if cols.include?(:last_accessed_at)
      drop_column :access_count if cols.include?(:access_count)
      drop_column :status if cols.include?(:status)
    end
  end
end
