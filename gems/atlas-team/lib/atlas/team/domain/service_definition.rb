# frozen_string_literal: true

module Atlas
  module Team
    class ServiceDefinition
      attr_reader :id, :team, :orchestrator_role, :discord_channels, :escalation_order

      def initialize(id:, team:, orchestrator_role:, discord_channels: [], escalation_order: [])
        @id = id.to_s
        @team = team.to_s
        @orchestrator_role = orchestrator_role.to_s
        @discord_channels = Array(discord_channels).map(&:to_s)
        @escalation_order = Array(escalation_order).map(&:to_s)
      end
    end
  end
end
