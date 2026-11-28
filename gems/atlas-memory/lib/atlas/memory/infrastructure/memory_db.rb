# frozen_string_literal: true

module Atlas
  module Memory
    module MemoryDb
      TABLE = :memories

      module_function

      def migrate!(db)
        json_type = db.database_type == :postgres ? :jsonb : :json

        db.create_table?(TABLE) do
          String :id, primary_key: true, size: 64
          String :scope, null: false
          String :scope_id, null: false
          String :cognitive_type, null: false
          String :kind, null: false
          String :content, null: false, text: true
          column :provenance, json_type, null: false, default: "{}"
          String :status, null: false, default: "active"
          Integer :access_count, null: false, default: 0
          DateTime :last_accessed_at, null: true
          DateTime :expires_at, null: true
          Float :importance_score, null: false, default: 0.5
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
        end

        ensure_retention_columns!(db)
        db.run(create_fts_index_sql(db)) unless fts_index_exists?(db)
        ensure_retention_indexes!(db)

        db
      end

      def ensure_retention_columns!(db)
        cols = db.schema(TABLE).map(&:first)
        db.alter_table(TABLE) do
          add_column :status, String, null: false, default: "active" unless cols.include?(:status)
          add_column :access_count, Integer, null: false, default: 0 unless cols.include?(:access_count)
          add_column :last_accessed_at, DateTime, null: true unless cols.include?(:last_accessed_at)
          add_column :expires_at, DateTime, null: true unless cols.include?(:expires_at)
          add_column :importance_score, Float, null: false, default: 0.5 unless cols.include?(:importance_score)
        end
      end

      def ensure_retention_indexes!(db)
        db.run("CREATE INDEX IF NOT EXISTS memories_status_scope ON memories(status, scope, scope_id)")
        db.run("CREATE INDEX IF NOT EXISTS memories_expires_at ON memories(expires_at)")
      rescue StandardError
        nil
      end

      def fts_index_exists?(db)
        if db.database_type == :postgres
          db.fetch(
            "SELECT 1 FROM pg_indexes WHERE indexname = 'memories_fts'"
          ).any?
        else
          db.indexes(TABLE).value?("memories_fts")
        end
      rescue StandardError
        false
      end

      def create_fts_index_sql(db)
        if db.database_type == :postgres
          "CREATE INDEX IF NOT EXISTS memories_fts ON memories " \
            "USING gin(to_tsvector('simple', content))"
        else
          "CREATE INDEX IF NOT EXISTS memories_fts ON memories(content)"
        end
      end
    end
  end
end
