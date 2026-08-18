# frozen_string_literal: true

require "securerandom"

module Atlas
  module Swarm
    class EventLog
      TABLE = :runtime_events

      def initialize(db)
        @db = db
      end

      def append(mission_id:, kind:, payload: {})
        return unless @db.table_exists?(TABLE)

        @db[TABLE].insert(
          session_id: mission_id.to_s,
          turn_id: SecureRandom.uuid,
          kind: kind.to_s,
          payload: JsonColumn.encode(@db, payload),
          occurred_at: Time.now.utc
        )
      end

      def list(mission_id:)
        return [] unless @db.table_exists?(TABLE)

        @db[TABLE]
          .where(session_id: mission_id.to_s)
          .order(:occurred_at, :id)
          .all
      end
    end
  end
end
