# frozen_string_literal: true

module Atlas
  module Supervisor
    class DelegationBus
      def initialize(
        llm_provider:,
        team_registry:,
        org_registry: nil,
        event_store: nil,
        hook_runner: nil,
        session_owner: nil
      )
        @llm_provider = llm_provider
        @team_registry = team_registry
        @org_registry = org_registry || Atlas::Team::OrgRegistry.new
        @event_store = event_store
        @hook_runner = hook_runner || Atlas::Tools::NoopHookRunner.new
        @session_owner = session_owner || {}
        @subagent_runner = SubagentRunner.new(
          llm_provider: llm_provider,
          team_registry: team_registry,
          event_store: event_store,
          hook_runner: @hook_runner,
          max_depth: @org_registry.max_subagent_depth
        )
      end

      def invoke_subagent(ctx, role:, task:, workdir_mode: "shared", context_keys: [])
        allowed = allowed_delegates(ctx)
        unless allowed.include?(role.to_s)
          return Atlas::Types::ResultMixin.failure(
            Atlas::Types::ValidationError.new("role #{role} is not a sibling delegate")
          )
        end

        @subagent_runner.call(
          parent_ctx: ctx,
          role: role,
          task: task,
          workdir_mode: workdir_mode,
          context_keys: context_keys
        )
      end

      def route_to_role(ctx, role:, task:)
        allowed = allowed_delegates(ctx)
        unless allowed.include?(role.to_s)
          return Atlas::Types::ResultMixin.failure(
            Atlas::Types::ValidationError.new("cannot route to #{role}")
          )
        end

        summary = HandoffSummarizer.new.call(task: task)
        owner = { team: ctx.team_id, role: role.to_s, summary: summary, escalate_count: ctx.escalate_count }
        @session_owner[:current] = owner
        Atlas::Types::ResultMixin.success(owner.merge(status: "routed"))
      end

      def escalate_to_service(ctx, service:, task:)
        current = @org_registry.for_team(ctx.team_id)
        order = current ? current.escalation_order : []
        unless order.include?(service.to_s)
          return Atlas::Types::ResultMixin.failure(
            Atlas::Types::ValidationError.new("service #{service} is not in escalation_order")
          )
        end
        if ctx.escalate_count.to_i >= @org_registry.max_escalations
          return Atlas::Types::ResultMixin.failure(
            Atlas::Types::ValidationError.new("max escalations exceeded")
          )
        end

        target = @org_registry.find(service)
        return target if target.failure?

        service_def = target.value!
        @hook_runner.emit(event: "before_escalate", payload: { from: ctx.team_id, to: service_def.team })
        summary = HandoffSummarizer.new.call(task: task)
        owner = {
          team: service_def.team,
          role: service_def.orchestrator_role,
          summary: summary,
          escalate_count: ctx.escalate_count.to_i + 1
        }
        @session_owner[:current] = owner
        @hook_runner.emit(event: "after_escalate", payload: owner)
        Atlas::Types::ResultMixin.success(owner.merge(status: "escalated"))
      end

      def take_owner!
        @session_owner.delete(:current)
      end

      private

      def allowed_delegates(ctx)
        result = @team_registry.role_profile(ctx.role)
        return [] if result.failure?

        result.value!.delegates_to
      end
    end
  end
end
