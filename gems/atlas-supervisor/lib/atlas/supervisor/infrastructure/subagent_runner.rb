# frozen_string_literal: true

require "fileutils"
require "securerandom"
require "tmpdir"

module Atlas
  module Supervisor
    class SubagentRunner
      include Atlas::Types::ResultMixin

      def initialize(
        llm_provider:,
        team_registry:,
        event_store: nil,
        hook_runner: nil,
        soul_loader: nil,
        max_depth: 2
      )
        @llm_provider = llm_provider
        @team_registry = team_registry
        @event_store = event_store
        @hook_runner = hook_runner || Atlas::Tools::NoopHookRunner.new
        @soul_loader = soul_loader || Atlas::Team::SoulLoader.new
        @max_depth = max_depth
        @role_tools = RoleToolRegistry.new(
          base_registry: base_with_delegation,
          team_registry: team_registry
        )
      end

      def call(parent_ctx:, role:, task:, workdir_mode: "shared", context_keys: [], max_turns: 5)
        workdir = nil
        depth = parent_ctx.subagent_depth.to_i + 1
        return failure(Atlas::Types::ValidationError.new("max subagent depth exceeded")) if depth > @max_depth

        profile_result = @team_registry.role_profile(role)
        return profile_result if profile_result.failure?

        workdir = resolve_workdir(parent_ctx, workdir_mode)
        child_session = SecureRandom.uuid
        @hook_runner.emit(event: "subagent_start", payload: { role: role, session_id: child_session })

        payload = Atlas::Runtime::SpanContext.with_child(
          kind: "subagent",
          session_id: parent_ctx.session_id || child_session,
          team: parent_ctx.team_id,
          role: role
        ) do |span|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          child_payload = run_child(parent_ctx, profile_result.value!, task, workdir, child_session, depth, context_keys, max_turns)
          record_subagent_span(parent_ctx, child_session, span, started, role)
          child_payload
        end

        record_stop(role, child_session, payload)
        success(payload)
      ensure
        cleanup_workdir(workdir, workdir_mode)
      end

      private

      def run_child(parent_ctx, profile, task, workdir, child_session, depth, context_keys, _max_turns)
        registry = @role_tools.for_role(profile.role)
        soul = @soul_loader.load(profile)
        slice = slice_blackboard(parent_ctx.blackboard, context_keys)
        summary = HandoffSummarizer.new.call(task: task, blackboard_slice: slice)
        builder = Atlas::Context::BuildContext.new(system_prompt: [soul, summary].reject(&:empty?).join("\n\n"))
        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: @llm_provider,
          tool_registry: registry,
          event_store: @event_store,
          context_builder: builder,
          hook_runner: @hook_runner
        )
        child_ctx = child_context(parent_ctx, workdir, depth, child_session)
        registry.with_context(child_ctx) do
          result = run_turn.call(
            session_id: child_session,
            user_message: task,
            system_role: profile.role,
            team: parent_ctx.team_id,
            tools: registry.llm_tools
          )
          return { summary: result.failure.to_s, status: "failed", session_id: child_session } if result.failure?

          value = result.value!
          { summary: value[:assistant_message].to_s, status: "ok", session_id: child_session, tokens_used: 0 }
        end
      end

      def child_context(parent_ctx, workdir, depth, session_id)
        role_profile = begin
          @team_registry.role_profile(parent_ctx.role).value!
        rescue StandardError
          nil
        end
        security = Atlas::Tools::SessionSecurity.build(
          surface: :workflow,
          role: role_profile,
          subagent_depth: depth,
          cwd: workdir,
          base_path_policy: parent_ctx.path_policy
        )
        # Subagent never less restrictive than parent isolation
        if parent_ctx.security_profile
          security[:security_profile] = parent_ctx.security_profile.merge_more_restrictive(security[:security_profile])
          security[:sandbox_runner] = Atlas::Tools::Sandbox::Resolver.new.for_profile(security[:security_profile])
          security[:isolation] = Atlas::Tools::SessionSecurity.isolation_info(
            security[:security_profile],
            security[:sandbox_runner]
          )
        end

        Atlas::Tools::ExecutionContext.new(
          cwd: workdir,
          memory_store: parent_ctx.memory_store,
          todos: [],
          shell_approval: parent_ctx.shell_approval,
          session_id: session_id,
          team_id: parent_ctx.team_id,
          role: parent_ctx.role,
          subagent_depth: depth,
          blackboard: parent_ctx.blackboard,
          trace_id: parent_ctx.trace_id,
          parent_span_id: parent_ctx.parent_span_id,
          escalate_count: parent_ctx.escalate_count,
          delegation_bus: parent_ctx.delegation_bus,
          path_policy: security[:path_policy] || parent_ctx.path_policy,
          allow_hosts: security[:allow_hosts].empty? ? parent_ctx.allow_hosts : security[:allow_hosts],
          spawn_budget: parent_ctx.spawn_budget,
          sandbox_runner: security[:sandbox_runner],
          security_profile: security[:security_profile],
          credential_broker: security[:credential_broker] || parent_ctx.credential_broker,
          network_env: security[:network_env],
          taint_tracker: security[:taint_tracker] || parent_ctx.taint_tracker
        )
      end

      def resolve_workdir(parent_ctx, mode)
        case mode.to_s
        when "isolated"
          Dir.mktmpdir("atlas-subagent-")
        when "worktree"
          create_worktree(parent_ctx.cwd)
        else
          parent_ctx.cwd
        end
      end

      def create_worktree(cwd)
        dest = File.join(Dir.tmpdir, "atlas-wt-#{SecureRandom.hex(6)}")
        ok = system("git", "-C", cwd, "worktree", "add", "--detach", dest, out: File::NULL, err: File::NULL)
        ok ? dest : Dir.mktmpdir("atlas-subagent-")
      end

      def cleanup_workdir(path, mode)
        return if path.nil? || mode.to_s == "shared"

        FileUtils.remove_entry(path) if File.directory?(path)
      rescue StandardError
        nil
      end

      def slice_blackboard(board, keys)
        Array(keys).each_with_object({}) do |key, acc|
          acc[key] = board.dig(*key.to_s.split(".")) if board.respond_to?(:dig)
        end
      end

      def record_stop(role, child_session, payload)
        @hook_runner.emit(
          event: "subagent_stop",
          payload: { role: role, session_id: child_session, status: payload[:status] }
        )
      end

      def record_subagent_span(parent_ctx, child_session, span, started_at, role)
        store = @event_store || Thread.current[:atlas_event_store]
        return unless store

        duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).to_i
        store.append(
          Atlas::Runtime::Events::SpanRecorded.new(
            session_id: (parent_ctx.session_id || child_session).to_s,
            turn_id: child_session.to_s,
            kind: "subagent",
            duration_ms: duration_ms,
            trace_id: span.trace_id,
            span_id: span.span_id,
            parent_span_id: span.parent_span_id,
            team: span.team || parent_ctx.team_id,
            role: role.to_s
          )
        )
      rescue StandardError
        nil
      end

      def base_with_delegation
        registry = Atlas::Tools::Boot.default_registry
        DelegationTools.register_all(registry)
        registry
      end
    end
  end
end
