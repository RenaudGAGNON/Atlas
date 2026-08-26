# frozen_string_literal: true

module Atlas
  module Tools
    CapabilityContext = Data.define(:surface, :role, :profile, :mission_id, :granted) do
      def self.cli(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL)
        new(surface: :cli, role: role, profile: profile, mission_id: mission_id, granted: granted)
      end

      def self.gateway(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL)
        new(surface: :gateway, role: role, profile: profile, mission_id: mission_id, granted: granted)
      end

      def self.workflow(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL)
        new(surface: :workflow, role: role, profile: profile, mission_id: mission_id, granted: granted)
      end

      def self.mcp(profile: "default", granted: Capabilities::ALL - ["shell:exec"])
        new(surface: :mcp, role: nil, profile: profile, mission_id: nil, granted: granted)
      end

      def self.cron(profile: "default", granted: %w[fs:read memory:read])
        new(surface: :cron, role: nil, profile: profile, mission_id: nil, granted: granted)
      end

      def self.admin(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL)
        new(surface: :admin, role: role, profile: profile, mission_id: mission_id, granted: granted)
      end

      def trusted?
        surface == :cli || surface == :workflow || surface == :admin
      end
    end
  end
end
