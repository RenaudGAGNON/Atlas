# frozen_string_literal: true

require "json"

module Atlas
  module Supervisor
    class RunMission
      include Atlas::Types::ResultMixin

      DEFAULT_TOKEN_ESTIMATE = 400

      def initialize(
        db,
        team_registry: nil,
        mission_repo: nil,
        blackboard_store: nil,
        start_mission: nil,
        on_complete: nil,
        mission_queue: nil
      )
        @db = db
        @team_registry = team_registry || Atlas::Team::TeamRegistry.new
        @mission_repo = mission_repo || Atlas::Mission::MissionRepository.new(db)
        @blackboard = blackboard_store || Atlas::Mission::SequelBlackboardStore.new(db)
        @start_mission = start_mission || Atlas::Mission::StartMission.new(db, mission_repo: @mission_repo)
        @reject_counts = Hash.new(0)
        @on_complete = on_complete
        @mission_queue = mission_queue
      end

      def call(mission_id: nil, mission_path: nil, llm_provider: nil, continue: false)
        runner = lambda do
          execute(mission_id: mission_id, mission_path: mission_path, llm_provider: llm_provider, continue: continue)
        end

        if @mission_queue
          @mission_queue.enqueue(kind: "mission", payload: { mission_id: mission_id, mission_path: mission_path }, &runner)
        else
          runner.call
        end
      end

      def execute(mission_id: nil, mission_path: nil, llm_provider: nil, continue: false)
        mission_result = load_mission(mission_id: mission_id, mission_path: mission_path, continue: continue)
        return mission_result if mission_result.failure?

        mission = mission_result.value!
        provider = llm_provider || Atlas::Runtime::ProviderFactory.build
        router = Atlas::Router::ResolveModel.new
        provider = wrap_provider(provider, router)
        budget = build_budget(mission, router)
        memory_store = MemoryContextWiring.memory_store(@db)
        context_builder = MemoryContextWiring.context_builder(
          memory_store: memory_store,
          blackboard_store: @blackboard,
          mission: mission,
          db: @db,
          llm_provider: provider
        )
        base_registry = Atlas::Tools::Boot.default_registry
        role_tools = RoleToolRegistry.new(base_registry: base_registry, team_registry: @team_registry)
        event_store = Atlas::Runtime::SequelEventStore.new(@db) if @db.table_exists?(:runtime_events)
        budget_guard = Atlas::Router::BudgetGuard.new(config: router.budget_config)

        loop do
          if budget.exhausted?
            return failure(Atlas::Types::BudgetExceededError.new("mission budget exhausted"))
          end

          runnable = runnable_steps(mission)
          break if runnable.empty?

          StepDispatcher.dispatch(runnable) do |step|
            execute_step(
              mission, step, provider, router, budget, role_tools,
              context_builder: context_builder,
              event_store: event_store,
              budget_guard: budget_guard
            )
          end

          @mission_repo.save!(mission)
          sync_mission_status!(mission)
          break if terminal_mission?(mission)
        end

        notify_complete(mission) if terminal_mission?(mission)
        success(mission: mission, budget: budget)
      end

      private

      def build_budget(mission, router)
        limits = Atlas::Types::BudgetLimits.from_config(router.budget_config)
        BudgetTracker.new(
          mission_budget: mission.constraints["budget_tokens"] || mission.constraints[:budget_tokens],
          limits: limits
        )
      end

      def wrap_provider(provider, router)
        fallbacks = router.fallback_chain.filter_map do |model|
          next if model.to_s.strip.empty?

          Atlas::Runtime::ProviderFactory.build_for_model(model)
        end
        return provider if fallbacks.empty?

        Atlas::Router::FallbackChain.new(primary: provider, fallbacks: fallbacks)
      end

      def load_mission(mission_id:, mission_path:, continue:)
        if continue && mission_id
          mission = @mission_repo.find(mission_id)
          return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

          return success(mission)
        end

        if mission_path
          started = @start_mission.call(path: mission_path, mission_id: mission_id)
          return started if started.failure?

          mission = started.value!
          MemoryContextWiring.ensure_project_layout!(mission)
          return success(mission)
        end

        if mission_id
          mission = @mission_repo.find(mission_id)
          return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

          return success(mission)
        end

        failure(Atlas::Types::ValidationError.new("mission_id or mission_path required"))
      end

      def runnable_steps(mission)
        mission.step_runs.select { |step| runnable?(mission, step) }
      end

      def runnable?(mission, step)
        return false unless step.pending?
        return false unless step.depends_on.all? { |dep| mission.step_run(dep)&.done? }

        true
      end

      def execute_step(mission, step, provider, router, budget, role_tools, context_builder:, event_store:, budget_guard:)
        role = step.payload["role"] || step.payload[:role]
        step.advance!
        budget.record(tokens: DEFAULT_TOKEN_ESTIMATE, iterations: 1)

        model_spec = router.call(task: { task_role: role }, mission: mission, budget_state: budget)
        model = model_spec.success? ? model_spec.value!.model : "openrouter/auto"

        registry = role_tools.for_role(role)
        memory_store = MemoryContextWiring.memory_store(@db)
        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: provider,
          tool_registry: registry,
          event_store: event_store,
          context_builder: context_builder,
          model: model,
          budget_guard: budget_guard,
          budget_state: budget
        )

        user_message = step.payload["prompt"] || mission.objective
        security = Atlas::Tools::SessionSecurity.build(surface: :cli, cwd: Dir.pwd)
        result = registry.with_context(
          Atlas::Tools::ExecutionContext.new(
            memory_store: memory_store,
            shell_approval: shell_approval_for_cli,
            **security.except(:egress_proxy, :isolation)
          )
        ) do
          run_turn.call(
            session_id: mission.id,
            user_message: user_message.to_s,
            system_role: role
          )
        end

        return step.fail!(error: result.failure) if result.failure?

        agent_output = normalize_agent_output(result.value!)
        if rejected?(agent_output)
          handle_reject(mission, step, agent_output)
        else
          step.complete!(output: agent_output)
          write_blackboard(mission, step, agent_output)
        end
      rescue Atlas::Types::ValidationError => e
        step.fail!(error: e.message)
      end

      def shell_approval_for_cli
        if ENV["ATLAS_AUTO_APPROVE"] == "1"
          Atlas::Tools::ShellApproval::AutoApprove.new
        else
          Atlas::Tools::ShellApproval::Callback.new do |command:, context:|
            warn "Approve shell? #{command} (y/N)"
            $stdin.gets.to_s.strip.downcase == "y"
          end
        end
      end

      def normalize_agent_output(response)
        case response
        when Hash
          if response.key?(:assistant_message)
            content = response[:assistant_message].to_s
            if content.match?(/\AREJECT:/i)
              { status: :rejected, content: content }
            else
              { status: :approved, content: content }
            end
          else
            response.transform_keys(&:to_sym)
          end
        else
          { status: :approved, content: response.to_s }
        end
      end

      def rejected?(output)
        output.is_a?(Hash) && (output[:status] == :rejected || output["status"] == "rejected")
      end

      def handle_reject(mission, step, output)
        cfg = step.payload["on_reject"] || step.payload[:on_reject]
        unless cfg
          step.fail!(error: output)
          return
        end

        target_id = (cfg["retry"] || cfg[:retry]).to_s
        max_rejects = (cfg["max"] || cfg[:max] || 1).to_i
        @reject_counts[step.step_id] += 1

        if @reject_counts[step.step_id] <= max_rejects
          mission.step_run(target_id)&.instance_variable_set(:@status, Atlas::Mission::StepRunStatus::PENDING)
          step.instance_variable_set(:@status, Atlas::Mission::StepRunStatus::PENDING)
        else
          step.fail!(error: output.merge(reason: "on_reject max exceeded"))
        end
      end

      def write_blackboard(mission, step, output)
        section = role_section(step.payload["role"] || step.payload[:role])
        Atlas::Mission::UpdateBlackboard.new(blackboard_store: @blackboard).call(
          mission_id: mission.id,
          section: section,
          key: step.step_id,
          value: output
        )
      end

      def role_section(role)
        case role.to_s
        when "architect" then "decisions"
        when "developer" then "artifacts"
        when "reviewer" then "reviews"
        else "outputs"
        end
      end

      def sync_mission_status!(mission)
        return unless mission.step_runs.all? { |s| s.done? || s.failed? }

        if mission.step_runs.any?(&:failed?)
          mission.mark_failed!
        else
          mission.mark_completed!
        end
      end

      def terminal_mission?(mission)
        [Atlas::Mission::MissionStatus::COMPLETED, Atlas::Mission::MissionStatus::FAILED].include?(mission.status)
      end

      def notify_complete(mission)
        @on_complete&.call(
          mission_id: mission.id,
          status: mission.status,
          summary: mission.objective.to_s
        )
      rescue StandardError
        nil
      end
    end
  end
end
