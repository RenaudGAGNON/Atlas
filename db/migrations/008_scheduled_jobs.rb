# frozen_string_literal: true

Sequel.migration do
  up do
    create_table?(:scheduled_jobs) do
      String :id, primary_key: true, size: 64
      String :name, null: false
      String :schedule_kind, null: false
      String :schedule_expr, null: false
      String :payload_kind, null: false
      String :payload_json, null: false, text: true
      TrueClass :enabled, null: false, default: true
      DateTime :next_run_at, null: true
      DateTime :last_run_at, null: true
      String :phase, null: true
      Integer :failure_count, null: false, default: 0
      String :last_error, null: true, text: true
      DateTime :created_at, null: false
      DateTime :updated_at, null: false
    end

    run "CREATE INDEX IF NOT EXISTS scheduled_jobs_enabled_next ON scheduled_jobs(enabled, next_run_at)"
  end

  down do
    run "DROP INDEX IF EXISTS scheduled_jobs_enabled_next"
    drop_table?(:scheduled_jobs)
  end
end
