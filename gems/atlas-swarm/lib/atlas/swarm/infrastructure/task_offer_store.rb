# frozen_string_literal: true

module Atlas
  module Swarm
    class TaskOfferStore
      TABLE = :swarm_task_offers

      def initialize(db)
        @db = db
      end

      def upsert(mission_id:, step_id:, role:, depends_on: [], payload: {})
        existing = @db[TABLE][mission_id: mission_id.to_s, step_id: step_id.to_s]
        return hydrate(existing) if existing

        insert_open(mission_id: mission_id, step_id: step_id, role: role, depends_on: depends_on, payload: payload)
        find(mission_id: mission_id, step_id: step_id)
      end

      def find(mission_id:, step_id:)
        row = @db[TABLE][mission_id: mission_id.to_s, step_id: step_id.to_s]
        row && hydrate(row)
      end

      def claim(mission_id:, step_id:, agent_id:)
        now = Time.now.utc
        updated = @db[TABLE].where(mission_id: mission_id.to_s, step_id: step_id.to_s, status: "open").update(
          status: "claimed",
          claimed_by: agent_id.to_s,
          claimed_at: now,
          updated_at: now
        )
        updated == 1 ? find(mission_id: mission_id, step_id: step_id) : nil
      end

      def complete(mission_id:, step_id:, agent_id:)
        now = Time.now.utc
        updated = @db[TABLE].where(
          mission_id: mission_id.to_s,
          step_id: step_id.to_s,
          status: "claimed",
          claimed_by: agent_id.to_s
        ).update(status: "completed", updated_at: now)
        updated == 1 ? find(mission_id: mission_id, step_id: step_id) : nil
      end

      def completed_step_ids(mission_id:)
        @db[TABLE].where(mission_id: mission_id.to_s, status: "completed").select_map(:step_id)
      end

      def list(mission_id: nil)
        dataset = @db[TABLE]
        dataset = dataset.where(mission_id: mission_id.to_s) if mission_id
        dataset.order(:mission_id, :step_id).all.map { |row| hydrate(row) }
      end

      private

      def insert_open(mission_id:, step_id:, role:, depends_on:, payload:)
        now = Time.now.utc
        @db[TABLE].insert(
          id: "#{mission_id}:#{step_id}",
          mission_id: mission_id.to_s,
          step_id: step_id.to_s,
          role: role.to_s,
          status: "open",
          depends_on: JsonColumn.encode(@db, Array(depends_on)),
          payload: JsonColumn.encode(@db, payload.is_a?(Hash) ? payload : {}),
          created_at: now,
          updated_at: now
        )
      end

      def hydrate(row)
        TaskOffer.new(
          id: row[:id],
          mission_id: row[:mission_id],
          step_id: row[:step_id],
          role: row[:role],
          status: row[:status],
          claimed_by: row[:claimed_by],
          claimed_at: row[:claimed_at],
          depends_on: JsonColumn.decode_array(row[:depends_on]),
          payload: JsonColumn.decode(row[:payload])
        )
      end
    end
  end
end
