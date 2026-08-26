# frozen_string_literal: true

require "json"
require "securerandom"

module Atlas
  module Supervisor
    class ImprovementProposalStore
      STATUSES = %w[proposed applied rejected].freeze

      def initialize(db)
        @db = db
        migrate!
      end

      def create!(session_id:, kind:, rationale:, payload: {})
        id = SecureRandom.uuid
        now = Time.now.utc
        @db[:improvement_proposals].insert(
          id: id,
          session_id: session_id.to_s,
          kind: kind.to_s,
          rationale: rationale.to_s,
          payload: encode_json(payload),
          status: "proposed",
          created_at: now,
          updated_at: now
        )
        find(id)
      end

      def find(id)
        row = @db[:improvement_proposals][id: id]
        row && hydrate(row)
      end

      def list(status: nil)
        ds = @db[:improvement_proposals].order(Sequel.desc(:created_at))
        ds = ds.where(status: status.to_s) if status
        ds.all.map { |row| hydrate(row) }
      end

      def update_status!(id, status)
        raise Atlas::Types::ValidationError, "invalid status" unless STATUSES.include?(status.to_s)

        @db[:improvement_proposals].where(id: id).update(status: status.to_s, updated_at: Time.now.utc)
        find(id)
      end

      def update_payload!(id, payload)
        proposal = find(id)
        raise Atlas::Types::ValidationError, "proposal not found" unless proposal

        merged = proposal[:payload].merge(payload.transform_keys(&:to_sym))
        @db[:improvement_proposals].where(id: id).update(
          payload: encode_json(merged),
          updated_at: Time.now.utc
        )
        find(id)
      end

      private

      def migrate!
        json_type = @db.database_type == :postgres ? :jsonb : :json
        @db.create_table?(:improvement_proposals) do
          String :id, primary_key: true, size: 36
          String :session_id, null: false
          String :kind, null: false
          String :rationale, null: false, text: true
          column :payload, json_type, null: false, default: "{}"
          String :status, null: false, default: "proposed"
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
        end
      end

      def hydrate(row)
        payload = row[:payload]
        payload = JSON.parse(payload) if payload.is_a?(String)
        {
          id: row[:id],
          session_id: row[:session_id],
          kind: row[:kind],
          rationale: row[:rationale],
          payload: deep_symbolize(payload.is_a?(Hash) ? payload : {}),
          status: row[:status],
          created_at: row[:created_at],
          updated_at: row[:updated_at]
        }
      end

      def deep_symbolize(value)
        case value
        when Hash then value.to_h { |k, v| [k.to_sym, deep_symbolize(v)] }
        when Array then value.map { |v| deep_symbolize(v) }
        else value
        end
      end

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end
    end
  end
end
