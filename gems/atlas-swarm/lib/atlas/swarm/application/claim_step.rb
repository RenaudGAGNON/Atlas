# frozen_string_literal: true

module Atlas
  module Swarm
    class ClaimStep
      include Atlas::Types::ResultMixin

      def initialize(db, bus: nil, event_log: nil, blackboard: nil)
        @db = db
        @registry = AgentRegistry.new(db)
        @store = TaskOfferStore.new(db)
        @bus = bus || MessageBus.new
        @event_log = event_log || EventLog.new(db)
        @blackboard = blackboard || Atlas::Mission::SequelBlackboardStore.new(db)
      end

      def call(agent_id:, mission_id:, step_id:)
        agent = @registry.find(agent_id)
        return failure(Error.new("agent #{agent_id} not registered", code: :agent_not_found)) unless agent

        @db.transaction { claim_inside_transaction(agent, mission_id, step_id) }
      end

      private

      def claim_inside_transaction(agent, mission_id, step_id)
        offer = @store.find(mission_id: mission_id, step_id: step_id)
        error = claim_precondition_error(agent, offer, mission_id, step_id)
        return failure(error) if error

        claimed = @store.claim(mission_id: mission_id, step_id: step_id, agent_id: agent.id)
        return failure(Error.new("offer #{step_id} already claimed", code: :already_claimed)) unless claimed

        @registry.mark_busy(agent.id)
        record(claimed, agent)
        success(claimed)
      end

      def claim_precondition_error(agent, offer, mission_id, step_id)
        return missing_offer_error(mission_id, step_id) unless offer
        return Error.new("offer #{step_id} is #{offer.status}", code: :already_claimed) unless offer.open?
        return role_mismatch_error(agent, offer) unless offer.role == agent.role
        return heartbeat_expired_error(agent) if agent.stale?
        unless dependencies_met?(offer)
          return Error.new("dependencies pending for #{step_id}", code: :dependency_pending)
        end

        nil
      end

      def missing_offer_error(mission_id, step_id)
        Error.new("offer #{mission_id}/#{step_id} not found", code: :offer_not_found)
      end

      def role_mismatch_error(agent, offer)
        Error.new("role #{agent.role} cannot claim #{offer.role} step", code: :role_mismatch)
      end

      def heartbeat_expired_error(agent)
        Error.new("agent #{agent.id} heartbeat expired", code: :heartbeat_expired)
      end

      def dependencies_met?(offer)
        return true if offer.depends_on.empty?

        completed = @store.completed_step_ids(mission_id: offer.mission_id)
        (offer.depends_on - completed).empty?
      end

      def record(offer, agent)
        payload = { step_id: offer.step_id, agent_id: agent.id, role: agent.role, status: offer.status }
        @event_log.append(mission_id: offer.mission_id, kind: "swarm.claimed", payload: payload)
        write_blackboard(offer, payload)
        @bus.publish(mission_id: offer.mission_id, event: "claimed", payload: payload)
      end

      def write_blackboard(offer, payload)
        @blackboard.write(
          mission_id: offer.mission_id,
          section: "swarm",
          key: "claim.#{offer.step_id}",
          value: payload
        )
      rescue StandardError
        nil
      end
    end
  end
end
