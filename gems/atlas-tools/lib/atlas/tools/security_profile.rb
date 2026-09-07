# frozen_string_literal: true

module Atlas
  module Tools
    # Resolved security tuple for an agent session (EPIC-50).
    class SecurityProfile
      TRUST_ORDER = %w[trusted normal untrusted].freeze
      ISOLATION_ORDER = %w[process container microvm].freeze
      PRESET_ORDER = %w[danger-full-access workspace-write read-only].freeze

      attr_reader :trust, :isolation, :permission_preset, :network_profile, :credential_scopes

      def initialize(
        trust: "trusted",
        isolation: "process",
        permission_preset: "workspace-write",
        network_profile: "deny-all",
        credential_scopes: []
      )
        @trust = normalize(trust, TRUST_ORDER, "trusted")
        @isolation = normalize(isolation, ISOLATION_ORDER, "process")
        @permission_preset = normalize(permission_preset, PRESET_ORDER, "workspace-write")
        @network_profile = network_profile.to_s.empty? ? "deny-all" : network_profile.to_s
        @credential_scopes = Array(credential_scopes).map(&:to_s).uniq
        enforce_invariants!
      end

      def self.from_agent(agent, role: nil, surface: :cli, subagent_depth: 0)
        role_defaults = role_security(role)
        surface_defaults = surface_security(surface)
        agent_h = agent.respond_to?(:to_h) ? agent.to_h : {}

        trust = first_present(agent_h["trust"], role_defaults[:trust], surface_defaults[:trust])
        isolation = first_present(agent_h["isolation"], role_defaults[:isolation], surface_defaults[:isolation])
        preset = first_present(
          agent_h["permission_preset"],
          role_defaults[:permission_preset],
          surface_defaults[:permission_preset]
        )
        network = first_present(
          agent_h["network_profile"],
          role_defaults[:network_profile],
          surface_defaults[:network_profile]
        )
        scopes = first_nonempty_array(
          agent_h["credential_scopes"],
          role_defaults[:credential_scopes],
          surface_defaults[:credential_scopes]
        )

        profile = new(
          trust: trust,
          isolation: isolation,
          permission_preset: preset,
          network_profile: network,
          credential_scopes: scopes
        )
        profile = profile.merge_more_restrictive(self.for_subagent_floor) if subagent_depth.to_i.positive?
        profile
      end

      def self.for_subagent_floor
        new(trust: "untrusted", isolation: "container", permission_preset: "workspace-write",
            network_profile: "deny-all", credential_scopes: [])
      end

      def self.surface_security(surface)
        case surface.to_sym
        when :cli, :admin
          { trust: "trusted", isolation: "process", permission_preset: "workspace-write",
            network_profile: "deny-all", credential_scopes: [] }
        when :workflow
          { trust: "trusted", isolation: "process", permission_preset: "workspace-write",
            network_profile: "deny-all", credential_scopes: [] }
        when :gateway
          { trust: "normal", isolation: "container", permission_preset: "workspace-write",
            network_profile: "deny-all", credential_scopes: [] }
        when :mcp
          { trust: "normal", isolation: "container", permission_preset: "read-only",
            network_profile: "deny-all", credential_scopes: [] }
        when :cron
          { trust: "trusted", isolation: "process", permission_preset: "read-only",
            network_profile: "deny-all", credential_scopes: [] }
        else
          { trust: "untrusted", isolation: "microvm", permission_preset: "read-only",
            network_profile: "deny-all", credential_scopes: [] }
        end
      end

      def self.role_security(role)
        return {} unless role

        {
          trust: role.respond_to?(:trust) ? role.trust : nil,
          isolation: role.respond_to?(:isolation) ? role.isolation : nil,
          permission_preset: role.respond_to?(:permission_preset) ? role.permission_preset : nil,
          network_profile: role.respond_to?(:network_profile) ? role.network_profile : nil,
          credential_scopes: role.respond_to?(:credential_scopes) ? role.credential_scopes : nil
        }.compact
      end

      def merge_more_restrictive(other)
        self.class.new(
          trust: more_restrictive(trust, other.trust, TRUST_ORDER),
          isolation: more_restrictive(isolation, other.isolation, ISOLATION_ORDER),
          permission_preset: more_restrictive(permission_preset, other.permission_preset, PRESET_ORDER),
          network_profile: other.network_profile == "deny-all" ? "deny-all" : network_profile,
          credential_scopes: credential_scopes & other.credential_scopes
        )
      end

      def trusted?
        trust == "trusted"
      end

      def read_only?
        permission_preset == "read-only"
      end

      def allow_write_roots(cwd = ".")
        case permission_preset
        when "read-only" then []
        when "workspace-write" then [cwd.to_s, "."]
        else nil # unrestricted by preset (PathPolicy deny list still applies)
        end
      end

      def to_h
        {
          "trust" => trust,
          "isolation" => isolation,
          "permission_preset" => permission_preset,
          "network_profile" => network_profile,
          "credential_scopes" => credential_scopes
        }
      end

      private

      def self.first_present(*values)
        values.find { |v| !v.nil? && !v.to_s.empty? }
      end
      private_class_method :first_present

      def self.first_nonempty_array(*values)
        values.each do |v|
          arr = Array(v).map(&:to_s)
          return arr unless arr.empty?
        end
        []
      end
      private_class_method :first_nonempty_array

      def normalize(value, order, default)
        v = value.to_s
        order.include?(v) ? v : default
      end

      def more_restrictive(a, b, order)
        order.index(a).to_i >= order.index(b).to_i ? a : b
      end

      def enforce_invariants!
        # danger-full-access + process only for trusted; else bump isolation
        if permission_preset == "danger-full-access" && isolation == "process" && trust != "trusted"
          @isolation = "container"
        end
        # untrusted never stays on process
        @isolation = "microvm" if trust == "untrusted" && isolation == "process"
      end
    end
  end
end
