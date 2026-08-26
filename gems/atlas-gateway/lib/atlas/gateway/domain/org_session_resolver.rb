# frozen_string_literal: true

module Atlas
  module Gateway
    class OrgSessionResolver
      def initialize(org_registry:, session_registry:, agent_registry: nil, surface: :discord)
        @org_registry = org_registry
        @session_registry = session_registry
        @agent_registry = agent_registry
        @surface = surface.to_sym
      end

      def resolve(user_id:, channel_id:)
        owner = @session_registry.owner_for(user_id: user_id)
        return owner if owner[:team] && owner[:role] && owner[:agent_id]

        agent = @agent_registry&.resolve_binding(surface: @surface, channel_id: channel_id)
        if agent
          return @session_registry.set_owner!(
            user_id: user_id,
            team: agent.team,
            role: agent.role,
            agent_id: agent.id,
            memory_scope: agent.memory_scope
          )
        end

        service = @org_registry.resolve_channel(channel_id) || @org_registry.default_service
        return {} unless service

        @session_registry.set_owner!(
          user_id: user_id,
          team: service.team,
          role: service.orchestrator_role
        )
      end
    end
  end
end
