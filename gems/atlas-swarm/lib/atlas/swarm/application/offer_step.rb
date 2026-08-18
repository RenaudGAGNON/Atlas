# frozen_string_literal: true

module Atlas
  module Swarm
    class OfferStep
      include Atlas::Types::ResultMixin

      def initialize(db, bus: nil, event_log: nil, blackboard: nil)
        @db = db
        @store = TaskOfferStore.new(db)
        @bus = bus || MessageBus.new
        @event_log = event_log || EventLog.new(db)
        @blackboard = blackboard || Atlas::Mission::SequelBlackboardStore.new(db)
      end

      def call(mission_id:, step_id:, role:, depends_on: [], payload: {})
        if mission_id.to_s.empty? || step_id.to_s.empty? || role.to_s.empty?
          return failure(Error.new("mission_id, step_id and role are required", code: :invalid))
        end

        offer = @store.upsert(
          mission_id: mission_id,
          step_id: step_id,
          role: role,
          depends_on: depends_on,
          payload: payload
        )
        record(offer)
        success(offer)
      end

      private

      def record(offer)
        payload = { step_id: offer.step_id, role: offer.role, status: offer.status }
        @event_log.append(mission_id: offer.mission_id, kind: "swarm.offered", payload: payload)
        write_blackboard(offer, payload)
        @bus.publish(mission_id: offer.mission_id, event: "offered", payload: payload)
      end

      def write_blackboard(offer, payload)
        @blackboard.write(
          mission_id: offer.mission_id,
          section: "swarm",
          key: "offer.#{offer.step_id}",
          value: payload
        )
      rescue StandardError
        nil
      end
    end
  end
end
