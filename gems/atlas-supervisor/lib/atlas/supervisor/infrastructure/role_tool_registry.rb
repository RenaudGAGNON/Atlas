# frozen_string_literal: true

module Atlas
  module Supervisor
    class RoleToolRegistry
      def initialize(base_registry:, team_registry:, agent_registry: nil)
        @base = base_registry
        @team_registry = team_registry
        @agent_registry = agent_registry
        @cache = {}
      end

      def for_role(role_name, agent: nil)
        role = role_name.to_s
        agent_key = agent.respond_to?(:id) ? agent.id : agent.to_s
        cache_key = "#{role}:#{agent_key}"
        @cache[cache_key] ||= build_filtered_registry(role, agent: resolve_agent(agent))
      end

      def tool_allowed?(role_name, tool_name, agent: nil)
        profile_result = @team_registry.role_profile(role_name)
        return true if profile_result.failure?

        profile = profile_result.value!
        name = tool_name.to_s
        return false unless profile.tool_allowed?(name)

        agent_obj = resolve_agent(agent)
        return true unless agent_obj

        agent_allows_tool?(agent_obj, name)
      end

      private

      def resolve_agent(agent)
        return agent if agent.respond_to?(:tools_allow) || agent.respond_to?(:id)
        return nil if agent.to_s.empty? || @agent_registry.nil?

        result = @agent_registry.find(agent)
        result.success? ? result.value! : nil
      rescue StandardError
        nil
      end

      def agent_allows_tool?(agent, tool_name)
        allow = agent.respond_to?(:tools_allow) ? Array(agent.tools_allow).map(&:to_s) : []
        deny = agent.respond_to?(:tools_deny) ? Array(agent.tools_deny).map(&:to_s) : []
        return false if deny.include?(tool_name)
        return true if allow.empty?

        allow.include?(tool_name)
      end

      def build_filtered_registry(role_name, agent: nil)
        profile_result = @team_registry.role_profile(role_name)
        return @base if profile_result.failure?

        profile = profile_result.value!
        allowed = profile.allowed_tools.to_set
        if agent
          deny = Array(agent.tools_deny).map(&:to_s)
          allow = Array(agent.tools_allow).map(&:to_s)
          allowed -= deny.to_set
          allowed &= allow.to_set unless allow.empty?
        end

        # Capabilities = role map ∪ caps declared on allowed tool definitions (packs).
        capabilities = profile.granted_capabilities.map(&:to_s)
        @base.definitions.each do |definition|
          next unless allowed.include?(definition.name)

          capabilities.concat(definition.capabilities)
        end
        capabilities = capabilities.uniq.map(&:to_sym)

        filtered = Atlas::Tools::Registry.new(
          granted_capabilities: capabilities,
          shell_approval: @base.shell_approval,
          policy_gate: @base.policy_gate,
          capability_context: @base.capability_context,
          hook_runner: @base.hook_runner,
          guardrails: @base.guardrails
        )
        @base.definitions.each do |definition|
          next unless allowed.include?(definition.name)

          filtered.register(definition.name, definition)
        end
        filtered
      end
    end
  end
end
