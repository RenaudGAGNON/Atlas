# frozen_string_literal: true

require "json"

module Atlas
  module Supervisor
    module DelegationTools
      module_function

      def register_all(registry)
        registry.register("invoke_subagent", invoke_subagent)
        registry.register("route_to_role", route_to_role)
        registry.register("escalate_to_service", escalate_to_service)
        registry
      end

      def invoke_subagent
        Atlas::Tools::Definition.build(:invoke_subagent) do
          description "Spawn a sibling role as a subagent with isolated context"

          params do
            required(:role).filled(:string)
            required(:task).filled(:string)
            optional(:workdir_mode).maybe(:string)
            optional(:context_keys).array(:string)
          end

          execute do |role:, task:, ctx:, workdir_mode: "shared", context_keys: []|
            Atlas::Supervisor::DelegationTools.dispatch(
              ctx, :invoke_subagent,
              role: role, task: task, workdir_mode: workdir_mode, context_keys: context_keys
            )
          end
        end
      end

      def route_to_role
        Atlas::Tools::Definition.build(:route_to_role) do
          description "Transfer session ownership to a sibling role"

          params do
            required(:role).filled(:string)
            required(:task).filled(:string)
          end

          execute do |role:, task:, ctx:|
            Atlas::Supervisor::DelegationTools.dispatch(ctx, :route_to_role, role: role, task: task)
          end
        end
      end

      def escalate_to_service
        Atlas::Tools::Definition.build(:escalate_to_service) do
          description "Escalate to another service orchestrator"

          params do
            required(:service).filled(:string)
            required(:task).filled(:string)
          end

          execute do |service:, task:, ctx:|
            Atlas::Supervisor::DelegationTools.dispatch(ctx, :escalate_to_service, service: service, task: task)
          end
        end
      end

      def dispatch(ctx, method, **)
        bus = ctx.delegation_bus
        return Atlas::Response.denied("delegation bus missing") unless bus

        result = bus.public_send(method, ctx, **)
        if result.success?
          Atlas::Response.text(JSON.generate(result.value!), details: result.value!)
        else
          Atlas::Response.denied(result.failure.message)
        end
      end
    end
  end
end
