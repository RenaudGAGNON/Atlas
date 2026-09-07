# frozen_string_literal: true

require "digest/sha2"
require "json"
require "yaml"

module Atlas
  module Tools
    class PolicyGate
      Decision = Data.define(:decision, :reason, :action_digest)

      DECISIONS = %i[allow deny require_approval].freeze

      RISK_SHELL = %w[shell:exec].freeze
      RISK_WRITE = %w[fs:write].freeze
      RISK_NET = %w[net:https mcp:external].freeze

      def initialize(config_path: nil, shadow: nil)
        @config = load_config(config_path)
        @shadow = shadow.nil? ? ENV["ATLAS_POLICY_SHADOW"] == "1" : shadow
      end

      def evaluate(action:, capabilities:, context:, params: {})
        digest = action_digest(action, capabilities, context, params)
        decision = resolve_decision(action, capabilities, context, params)
        if @shadow && decision != :allow
          warn "[policy-shadow] #{action} -> #{decision} (#{digest[0, 12]})"
          return Decision.new(decision: :allow, reason: "shadow mode", action_digest: digest)
        end

        Decision.new(decision: decision, reason: decision_reason(decision, action), action_digest: digest)
      end

      # EPIC-44: when any capability is listed under parallel_tools.deny_capabilities,
      # ExecuteTools runs the round sequentially instead of in parallel.
      def parallel_allowed?(capabilities:)
        deny = Array(
          @config.dig("parallel_tools", "deny_capabilities") ||
          @config.dig(:parallel_tools, :deny_capabilities)
        ).map(&:to_s)
        return true if deny.empty?

        !Array(capabilities).map(&:to_s).intersect?(deny)
      end

      def action_digest(action, capabilities, context, params)
        payload = {
          action: action.to_s,
          capabilities: Array(capabilities).map(&:to_s).sort,
          surface: context.surface.to_s,
          role: context.role.to_s,
          mission_id: context.mission_id.to_s,
          params: normalize_params(params)
        }
        Digest::SHA256.hexdigest(JSON.generate(payload))
      end

      private

      def load_config(path)
        config_path = path || default_config_path
        return {} unless config_path && File.file?(config_path)

        YAML.safe_load_file(config_path, symbolize_names: false) || {}
      rescue StandardError
        {}
      end

      def default_config_path
        env = ENV.fetch("ATLAS_POLICY_CONFIG", nil)
        return env if env && File.file?(env)

        File.expand_path("../../../../../../config/policy.yml", __dir__)
      end

      def resolve_decision(action, capabilities, context, params)
        caps = Array(capabilities).map(&:to_s)
        surface = context.surface.to_s

        return surface_rule(surface) if surface_rule(surface) == :deny

        return :require_approval if action.to_s == "context_file.load"
        return :require_approval if caps.include?("secrets:mint") && !scope_allowed?(params, context)
        return :require_approval if caps.intersect?(RISK_SHELL) && !context.trusted?
        return :require_approval if shell_risky?(params) && caps.include?("shell:exec")
        return :require_approval if caps.intersect?(RISK_WRITE) && write_outside_cwd?(params, context)
        return :require_approval if caps.intersect?(RISK_NET) && surface == "gateway"

        cap_rule = capability_trust_rule(caps, context)
        return cap_rule if cap_rule

        surface_default(surface)
      end

      def capability_trust_rule(caps, context)
        rules = @config["capabilities"] || {}
        caps.each do |cap|
          entry = rules[cap] || rules[cap.to_s]
          next unless entry.is_a?(Hash)

          key = context.trusted? ? "trusted" : "untrusted"
          decision = entry[key] || entry[key.to_sym]
          return decision.to_sym if decision && DECISIONS.include?(decision.to_sym)
        end
        nil
      end

      def scope_allowed?(params, context)
        scope = (params[:scope] || params["scope"]).to_s
        return false if scope.empty?

        profile = context.respond_to?(:security_profile) ? context.security_profile : nil
        return false unless profile

        Array(profile.credential_scopes).include?(scope)
      end

      def surface_rule(surface)
        rules = @config.dig("surfaces", surface) || {}
        decision = rules["default"] || rules[:default]
        return decision.to_sym if decision && DECISIONS.include?(decision.to_sym)

        nil
      end

      def surface_default(surface)
        case surface
        when "cli", "workflow", "admin" then :allow
        when "gateway" then :require_approval
        when "cron" then :deny
        when "mcp" then :allow
        else :require_approval
        end
      end

      def shell_risky?(params)
        command = (params[:command] || params["command"]).to_s
        return true if command.match?(/[|;`$<>]/)
        return true if ShellFilter.blocked?(command)

        false
      end

      def write_outside_cwd?(params, context)
        path = (params[:path] || params["path"]).to_s
        return false if path.empty?

        !path.start_with?(".") && path.start_with?("/")
      end

      def normalize_params(params)
        params.transform_keys(&:to_s).sort.to_h.transform_values(&:to_s)
      end

      def decision_reason(decision, action)
        "#{decision} for #{action}"
      end
    end
  end
end

require "json"
