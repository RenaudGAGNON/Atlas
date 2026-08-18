# frozen_string_literal: true

module Atlas
  module Memory
    module FailuresDb
      FAILURES = :failure_records
      DECISIONS = :decisions

      module_function

      def migrate!(db)
        json_type = db.database_type == :postgres ? :jsonb : :json

        db.create_table?(FAILURES) do
          String :id, primary_key: true, size: 64
          String :project_id, null: false
          String :task_id, null: false
          String :attempt_id, null: false
          String :root_cause, text: true
          String :fix_applied, text: true
          String :preventive_rule, text: true
          String :status, null: false, default: "open"
          column :metadata, json_type, null: false, default: "{}"
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
        end

        db.create_table?(DECISIONS) do
          String :id, primary_key: true, size: 64
          String :project_id, null: false
          String :summary, null: false, text: true
          column :chosen, json_type, null: false, default: "{}"
          column :rejected, json_type, null: false, default: "[]"
          String :rationale, text: true
          String :author
          String :superseded_by, size: 64
          DateTime :created_at, null: false
        end

        db
      end
    end
  end
end
