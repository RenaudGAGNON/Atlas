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
        ttl = AgentInstance.heartbeat_ttl
        {
          mode: "lite",
          discovery: false,
          multi_host: false,
          heartbeat_ttl: ttl,
          bus: @bus.backend_name,
          agents: @registry.list.map { |agent| serialize_agent(agent, ttl) },
          offers: @store.list(mission_id: mission_id).map(&:to_h)
        }
      end

      private

      def serialize_agent(agent, ttl)
        stale = agent.stale?(ttl: ttl)
        agent.to_h.merge(stale: stale, freshness: stale ? "stale" : "live")
      end
    end
  end
end
