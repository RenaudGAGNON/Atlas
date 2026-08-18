# frozen_string_literal: true

module Atlas
  module Swarm
    class SwarmStatus
      def initialize(db, bus: nil)
        @registry = AgentRegistry.new(db)
        @store = TaskOfferStore.new(db)
        @bus = bus || MessageBus.new
      end

      def call(mission_id: nil)
        {
          mode: "lite",
          discovery: false,
          multi_host: false,
          bus: @bus.backend_name,
          agents: @registry.list.map(&:to_h),
          offers: @store.list(mission_id: mission_id).map(&:to_h)
        }
      end
    end
  end
end
