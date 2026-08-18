# frozen_string_literal: true

module Atlas
  module Swarm
    class CompleteStep
      include Atlas::Types::ResultMixin

      def initialize(db, bus: nil, event_log: nil, blackboard: nil)
        @registry = AgentRegistry.new(db)
        @store = TaskOfferStore.new(db)
        @bus = bus || MessageBus.new
        @event_log = event_log || EventLog.new(db)
        @blackboard = blackboard || Atlas::Mission::SequelBlackboardStore.new(db)
      end

      def call(agent_id:, mission_id:, step_id:)
        agent = @registry.find(agent_id)
        return failure(Error.new("agent #{agent_id} not registered", code: :agent_not_found)) unless agent

        offer = @store.find(mission_id: mission_id, step_id: step_id)
        error = complete_precondition_error(agent, offer, agent_id, step_id)
        return failure(error) if error

        completed = @store.complete(mission_id: mission_id, step_id: step_id, agent_id: agent.id)
        return failure(Error.new("could not complete #{step_id}", code: :complete_failed)) unless completed

        @registry.mark_idle(agent.id)
        record(completed, agent)
        success(completed)
      end

      private

      def complete_precondition_error(agent, offer, agent_id, step_id)
        return Error.new("offer not found for #{step_id}", code: :offer_not_found) unless offer
        return Error.new("agent #{agent_id} does not hold #{step_id}", code: :not_holder) unless holder?(offer, agent)

        nil
      end

      def holder?(offer, agent)
        offer.claimed? && offer.claimed_by.to_s == agent.id
      end

      def record(offer, agent)
        payload = { step_id: offer.step_id, agent_id: agent.id, status: offer.status }
        @event_log.append(mission_id: offer.mission_id, kind: "swarm.completed", payload: payload)
        write_blackboard(offer, payload)
        @bus.publish(mission_id: offer.mission_id, event: "completed", payload: payload)
      end

      def write_blackboard(offer, payload)
        @blackboard.write(
          mission_id: offer.mission_id,
          section: "swarm",
          key: "complete.#{offer.step_id}",
          value: payload
        )
      rescue StandardError
        nil
      end
    end
  end
end
