# frozen_string_literal: true

module Atlas
  module Tools
    CapabilityContext = Data.define(
      :surface, :role, :profile, :mission_id, :granted, :trust_level, :security_profile
    ) do
      def self.cli(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL, trust_level: nil,
                   security_profile: nil)
        build(:cli, profile:, role:, mission_id:, granted:, trust_level:, security_profile:)
      end

      def self.gateway(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL, trust_level: nil,
                       security_profile: nil)
        build(:gateway, profile:, role:, mission_id:, granted:, trust_level:, security_profile:)
      end

      def self.workflow(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL, trust_level: nil,
                        security_profile: nil)
        build(:workflow, profile:, role:, mission_id:, granted:, trust_level:, security_profile:)
      end

      def self.mcp(profile: "default", granted: Capabilities::ALL - ["shell:exec"], trust_level: nil,
                   security_profile: nil)
        build(:mcp, profile:, role: nil, mission_id: nil, granted:, trust_level:, security_profile:)
      end

      def self.cron(profile: "default", granted: %w[fs:read memory:read], trust_level: nil, security_profile: nil)
        build(:cron, profile:, role: nil, mission_id: nil, granted:, trust_level:, security_profile:)
      end

      def self.admin(profile: "default", role: nil, mission_id: nil, granted: Capabilities::ALL, trust_level: nil,
                     security_profile: nil)
        build(:admin, profile:, role:, mission_id:, granted:, trust_level:, security_profile:)
      end

      def self.build(surface, profile:, role:, mission_id:, granted:, trust_level:, security_profile:)
        sec = security_profile || SecurityProfile.surface_security(surface).then do |h|
          SecurityProfile.new(**h.transform_keys(&:to_sym))
        end
        level = (trust_level || sec.trust).to_s
        new(
          surface: surface,
          role: role,
          profile: profile,
          mission_id: mission_id,
          granted: granted,
          trust_level: level,
          security_profile: sec
        )
      end
      private_class_method :build

      def trusted?
        trust_level == "trusted" || (trust_level.to_s.empty? && (surface == :cli || surface == :workflow || surface == :admin))
      end

      def with_security_profile(profile)
        with(trust_level: profile.trust, security_profile: profile)
      end
    end
  end
end
