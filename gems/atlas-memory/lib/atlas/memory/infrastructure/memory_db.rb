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
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
        end

        db.run(create_fts_index_sql(db)) unless fts_index_exists?(db)

        db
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
