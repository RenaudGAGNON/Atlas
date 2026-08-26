# frozen_string_literal: true

require "json"
require "securerandom"

module Atlas
  module Admin
    class AuditStore
      TABLE = :operator_audit_events

      def initialize(db)
        @db = db
        migrate!
      end

      def record!(action:, actor: "operator", resource: nil, payload: {})
        row = {
          id: SecureRandom.uuid,
          action: action.to_s,
          actor: actor.to_s,
          resource: resource&.to_s,
          payload: encode(payload),
          created_at: Time.now.utc
        }
        @db[TABLE].insert(row)
        row
      end

      def list(limit: 100)
        @db[TABLE].order(Sequel.desc(:created_at)).limit(limit).all.map { |r| hydrate(r) }
      end

      private

      def migrate!
        json_type = @db.database_type == :postgres ? :jsonb : :json
        @db.create_table?(TABLE) do
          String :id, primary_key: true, size: 36
          String :action, null: false
          String :actor, null: false, default: "operator"
          String :resource, text: true
          column :payload, json_type, null: false, default: "{}"
          DateTime :created_at, null: false
        end
      end

      def encode(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def hydrate(row)
        payload = row[:payload]
        payload = JSON.parse(payload, symbolize_names: true) if payload.is_a?(String)
        payload = payload.transform_keys(&:to_sym) if payload.is_a?(Hash)
        {
          id: row[:id],
          action: row[:action],
          actor: row[:actor],
          resource: row[:resource],
          payload: payload || {},
          created_at: row[:created_at]
        }
      end
    end
  end
end
