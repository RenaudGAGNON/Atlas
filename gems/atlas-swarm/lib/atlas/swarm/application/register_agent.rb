# frozen_string_literal: true

module Atlas
  module Swarm
    class RegisterAgent
      include Atlas::Types::ResultMixin

      def initialize(db)
        @registry = AgentRegistry.new(db)
      end

      def call(role:, team:, id: nil)
        return failure(Error.new("role and team are required", code: :invalid)) if role.to_s.empty? || team.to_s.empty?

        success(@registry.register(role: role, team: team, id: id))
      end
    end
  end
end
