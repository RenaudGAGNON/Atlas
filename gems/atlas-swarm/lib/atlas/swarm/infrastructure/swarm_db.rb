# frozen_string_literal: true

module Atlas
  module Swarm
    module SwarmDb
      AGENTS = :swarm_agents
      OFFERS = :swarm_task_offers
      EVENTS = :runtime_events

      module_function

      def migrate!(db)
        json_type = db.database_type == :postgres ? :jsonb : :json
        create_agents_table(db)
        create_offers_table(db, json_type)
        create_events_table(db, json_type)
        db
      end

      def create_agents_table(db)
        db.create_table?(AGENTS) do
          String :id, primary_key: true, size: 64
          String :role, null: false
          String :team, null: false
          String :status, null: false, default: "idle"
          String :host, null: false, default: "localhost"
          Integer :pid, null: true
          DateTime :last_heartbeat, null: false
          DateTime :created_at, null: false
        end
      end

      def create_offers_table(db, json_type)
        db.create_table?(OFFERS) do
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

      def create_events_table(db, json_type)
        db.create_table?(EVENTS) do
          primary_key :id
          String :session_id, null: false, size: 36
          String :turn_id, null: false, size: 36
          String :kind, null: false, text: true
          column :payload, json_type, null: false, default: "{}"
          DateTime :occurred_at, null: false
        end
      end
    end
  end
end
