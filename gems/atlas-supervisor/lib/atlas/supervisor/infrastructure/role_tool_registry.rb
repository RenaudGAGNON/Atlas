# frozen_string_literal: true

module Atlas
  module Supervisor
    class RoleToolRegistry
      def initialize(base_registry:, team_registry:)
        @base = base_registry
        @team_registry = team_registry
        @cache = {}
      end

      def for_role(role_name)
        role = role_name.to_s
        @cache[role] ||= build_filtered_registry(role)
      end

      def tool_allowed?(role_name, tool_name)
        profile_result = @team_registry.role_profile(role_name)
        return true if profile_result.failure?

        profile_result.value!.tool_allowed?(tool_name)
      end

      private

      def build_filtered_registry(role_name)
        profile_result = @team_registry.role_profile(role_name)
        return @base if profile_result.failure?

        profile = profile_result.value!
        allowed = profile.allowed_tools.to_set
        capabilities = profile.granted_capabilities.map(&:to_sym)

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
