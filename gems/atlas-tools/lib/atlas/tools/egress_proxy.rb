# frozen_string_literal: true

module Atlas
  module Tools
    # Domain-aware egress gate + audit (EPIC-52). ShellFilter remains defense-in-depth.
    class EgressProxy
      Event = Data.define(:decision, :host, :profile_id, :reason)

      def initialize(profile:, audit: nil)
        @profile = profile.is_a?(NetworkProfile) ? profile : NetworkProfile.load(profile.to_s)
        @audit = audit || ->(_event) {}
      end

      attr_reader :profile

      def allow?(host)
        host = host.to_s.downcase
        ok = @profile.host_allowed?(host)
        event = Event.new(
          decision: ok ? :allow : :deny,
          host: host,
          profile_id: @profile.id,
          reason: ok ? "allowlist" : "deny-all or not listed"
        )
        @audit.call(event)
        ok
      end

      def network_env
        @profile.sandbox_env
      end
    end
  end
end
