# frozen_string_literal: true

module Atlas
  module Supervisor
    class RunWorkflow
      include Atlas::Types::ResultMixin

      DEFAULT_TOKEN_ESTIMATE = 500

      def initialize(
        db,
        team_registry: nil,
        start_workflow: nil,
        run_repo: nil,
        budget_tracker: nil,
        budget_guard: nil,
        human_approval: nil,
        on_complete: nil
      )
        @db = db
        @team_registry = team_registry || Atlas::Team::TeamRegistry.new
        @start_workflow = start_workflow || Atlas::Mission::StartWorkflowRun.new(db)
        @run_repo = run_repo || Atlas::Mission::WorkflowRunRepository.new(db)
        @budget_tracker = budget_tracker
        @budget_guard = budget_guard
        @human_approval = human_approval || Atlas::Workflow::StubHumanApproval.new(auto_approve: false)
        @on_complete = on_complete
        @mission_queue = nil
      end

      def with_mission_queue(queue)
        @mission_queue = queue
        self
      end

      def call(
        workflow_path: nil,
        inputs: {},
        team_id: nil,
        mission_id: nil,
        continue: false,
        checkpoint: false,
        llm_provider: nil,
        base_tool_registry: nil,
        eval: false,
        resume_step: nil,
        human_payload: {},
        mission_queue: nil
      )
        queue = mission_queue || @mission_queue
        runner = lambda do
          execute(
            workflow_path: workflow_path,
            inputs: inputs,
            team_id: team_id,
            mission_id: mission_id,
            continue: continue,
            checkpoint: checkpoint,
            llm_provider: llm_provider,
            base_tool_registry: base_tool_registry,
            eval: eval,
            resume_step: resume_step,
            human_payload: human_payload
          )
        end

        if queue
          queue.enqueue(
            kind: "workflow",
            payload: { workflow_path: workflow_path, mission_id: mission_id },
            &runner
          )
        else
          runner.call
        end
      end

      def execute(
        workflow_path: nil,
        inputs: {},
        team_id: nil,
        mission_id: nil,
        continue: false,
        checkpoint: false,
        llm_provider: nil,
        base_tool_registry: nil,
        eval: false,
        resume_step: nil,
        human_payload: {}
      )
        previous_store = Thread.current[:atlas_event_store]
        previous_db = Thread.current[:atlas_improve_db]

        started = load_or_start(
          workflow_path: workflow_path,
          inputs: inputs,
          team_id: team_id,
          mission_id: mission_id,
          continue: continue || !resume_step.nil?
        )
        return started if started.failure?

        payload = started.value!
        mission = payload[:mission]
        workflow = payload[:workflow]
        run = payload[:workflow_run]

        MemoryContextWiring.ensure_project_layout!(mission)

        budget = build_budget(mission)
        if budget.exhausted?
          return failure(Atlas::Types::BudgetExceededError.new("mission budget exhausted"))
        end

        executor = build_executor(
          llm_provider: llm_provider,
          base_tool_registry: base_tool_registry,
          budget: budget,
          mission: mission,
          workflow: workflow
        )

        event_store = ensure_event_store
        Thread.current[:atlas_event_store] = event_store
        Thread.current[:atlas_improve_db] = @db

        exec_result = if resume_step
                        executor.resume(
                          run: run,
                          workflow: workflow,
                          step_id: resume_step,
                          human_payload: human_payload
                        )
                      elsif continue
                        executor.continue_run(workflow, run)
                      else
                        executor.run(workflow: workflow, inputs: run.inputs, blackboard: run.blackboard)
                      end
        return exec_result if exec_result.failure?

        finished_run = exec_result.value!
        @run_repo.save!(mission: mission, run: finished_run)

        budget_error = budget_error_from(finished_run)
        return failure(budget_error) if budget_error

        if checkpoint
          Atlas::Mission::CreateCheckpoint.new(@db).call(
            mission_id: mission.id,
            cost_tokens: budget.consumed
          )
        end

        run_post_mission_eval(mission: mission, budget: budget, run: finished_run) if eval
        schedule_memory_jobs!(mission)

        unless finished_run.waiting_human?
          notify_complete(mission: mission, run: finished_run)
        end

        export_trajectory!(mission: mission, run: finished_run, budget: budget)
        sync_decisions_graph!(mission: mission)

        success(
          mission: mission,
          workflow: workflow,
          workflow_run: finished_run,
          budget: budget
        )
      ensure
        Thread.current[:atlas_event_store] = previous_store
        Thread.current[:atlas_improve_db] = previous_db
        close_mcp_host
      end

      private

      def ensure_event_store
        return nil unless @db

        unless @db.table_exists?(:runtime_events)
          @db.create_table?(:runtime_events) do
            primary_key :id
            String :session_id, null: false
            String :turn_id, null: false
            String :kind, null: false, text: true
            String :payload, null: false, default: "{}"
            DateTime :occurred_at, null: false
          end
        end
        Atlas::Runtime::SequelEventStore.new(@db)
      rescue StandardError
        nil
      end

      def load_or_start(workflow_path:, inputs:, team_id:, mission_id:, continue:)
        return load_existing(mission_id, workflow_path) if continue

        resolved_path = resolve_workflow_path(workflow_path, team_id)
        return resolved_path if resolved_path.failure?

        @start_workflow.call(
          workflow_path: resolved_path.value!,
          inputs: inputs,
          mission_id: mission_id
        )
      end

      def load_existing(mission_id, workflow_path)
        return failure(Atlas::Types::ValidationError.new("mission_id required for continue")) unless mission_id

        mission = Atlas::Mission::MissionRepository.new(@db).find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        loader = Atlas::Workflow::LoadWorkflow.new
        wf_path = workflow_path || workflow_path_for(mission)
        return failure(Atlas::Types::NotFoundError.new("workflow path required")) unless wf_path

        workflow_result = loader.call(wf_path)
        return workflow_result if workflow_result.failure?

        workflow = workflow_result.value!
        run = @run_repo.load!(mission_id: mission.id, workflow: workflow)
        success(mission: mission, workflow: workflow, workflow_run: run)
      end

      def workflow_path_for(mission)
        return nil unless mission.workflow_id

        File.join(@team_registry.config_root, Atlas::Team::TeamRegistry::DEFAULT_WORKFLOWS_DIR,
                  "#{mission.workflow_id}.yml")
      end

      def resolve_workflow_path(workflow_path, team_id)
        if workflow_path.nil? || workflow_path.empty?
          return failure(Atlas::Types::ValidationError.new("workflow_path required"))
        end

        return success(workflow_path) if File.file?(workflow_path)

        return failure(Atlas::Types::NotFoundError.new("workflow file not found: #{workflow_path}")) unless team_id

        ref = File.basename(workflow_path, ".yml")
        @team_registry.resolve_workflow_path(team_id: team_id, workflow_ref: ref)
      end

      def build_budget(mission)
        router = Atlas::Router::ResolveModel.new
        limits = Atlas::Types::BudgetLimits.from_config(router.budget_config)
        @budget_tracker || BudgetTracker.new(
          mission_budget: mission.constraints["budget_tokens"] || mission.constraints[:budget_tokens],
          limits: limits
        )
      end

      def blackboard_workdir(snap)
        entry = snap.dig("fs", "workdir") || snap.dig(:fs, :workdir)
        return Dir.pwd unless entry

        value = entry.is_a?(Hash) ? (entry["value"] || entry[:value]) : entry
        value.to_s.empty? ? Dir.pwd : value.to_s
      end

      def build_executor(llm_provider:, base_tool_registry:, budget:, mission:, workflow:)
        if base_tool_registry
          base_registry = base_tool_registry
          DelegationTools.register_all(base_registry)
          attach_mcp(base_registry)
          boot_hook_runner = nil
        else
          boot = Atlas::Boot.for(surface: :workflow, config_root: @team_registry.config_root)
          base_registry = boot.registry
          boot_hook_runner = boot.hook_runner
        end
        role_tools = RoleToolRegistry.new(base_registry: base_registry, team_registry: @team_registry)
        org_registry = Atlas::Team::OrgRegistry.new(config_root: @team_registry.config_root)

        handler_registry = Atlas::Workflow::HandlerRegistry.new
        Atlas::Tools::WorkflowHandlers.register_all(handler_registry)

        router = build_router(llm_provider: llm_provider)
        provider = wrap_provider(llm_provider || build_stub_llm, router)
        memory_store = MemoryContextWiring.memory_store(@db)
        blackboard_store = Atlas::Mission::SequelBlackboardStore.new(@db)
        context_builder = MemoryContextWiring.context_builder(
          memory_store: memory_store,
          blackboard_store: blackboard_store,
          mission: mission,
          db: @db,
          system_prompt: mcp_system_prompt,
          llm_provider: provider
        )

        reload_subscriber = build_reload_subscriber(base_registry)
        budget_guard = build_budget_guard(router)
        delegation_bus = DelegationBus.new(
          llm_provider: provider,
          team_registry: @team_registry,
          org_registry: org_registry,
          event_store: nil
        )

        run_turn = lambda do |session_id:, user_message:, system_role:, **|
          budget.record_tokens(DEFAULT_TOKEN_ESTIMATE)
          if budget.exhausted?
            return failure(Atlas::Types::BudgetExceededError.new("mission budget exhausted"))
          end

          model_spec = router.call(task: { task_role: system_role }, mission: mission, budget_state: budget)
          model = model_spec.success? ? model_spec.value!.model : "gpt-4o-mini"

          registry = role_tools.for_role(system_role)
          turn = Atlas::Runtime::RunTurn.new(
            llm_provider: provider,
            tool_registry: registry,
            context_builder: context_builder,
            model: model,
            reload_subscriber: reload_subscriber,
            budget_guard: budget_guard,
            budget_state: budget,
            hook_runner: boot_hook_runner,
            event_store: Thread.current[:atlas_event_store]
          )

          snap = blackboard_store.snapshot(mission_id: mission.id)
          workdir = blackboard_workdir(snap)
          role_obj = begin
            @team_registry.role_profile(system_role).value!
          rescue StandardError
            nil
          end
          security = Atlas::Tools::SessionSecurity.build(
            surface: :workflow,
            role: role_obj,
            cwd: workdir
          )
          registry.with_context(
            Atlas::Tools::ExecutionContext.new(
              cwd: workdir,
              memory_store: memory_store,
              session_id: session_id,
              team_id: mission.team_id,
              role: system_role,
              blackboard: snap,
              delegation_bus: delegation_bus,
              **security.except(:egress_proxy, :isolation)
            )
          ) do
            turn.call(
              session_id: session_id,
              user_message: user_message,
              system_role: system_role,
              team: mission.team_id
            )
          end
        end

        Atlas::Workflow::WorkflowExecutor.new(
          handler_registry: handler_registry,
          llm_provider: provider,
          run_turn: run_turn,
          human_approval: @human_approval,
          early_stop_min_score: early_stop_threshold(workflow: workflow, mission: mission),
          on_step_done: early_stop_callback
        )
      end

      def early_stop_callback
        lambda do |run:, workflow:, threshold:|
          score = Atlas::Eval::EvaluateMission.progress_score(artifacts: run.blackboard)
          score >= threshold ? :early_stop : nil
        end
      end

      def early_stop_threshold(workflow:, mission:)
        return workflow.early_stop_min_score if workflow&.early_stop_min_score

        team_id = mission.team_id
        result = @team_registry.find(team_id)
        return nil if result.failure?

        result.value!.early_stop_min_score
      end

      def attach_mcp(registry)
        host = start_mcp_host
        host&.register_into(registry)
      end

      def start_mcp_host
        return @mcp_host if defined?(@mcp_host)

        require "atlas/mcp"
        host = Atlas::Mcp::Host.new
        host.start
        @mcp_host = host
      rescue StandardError
        @mcp_host = nil
      end

      def mcp_system_prompt
        bundle = defined?(@mcp_host) ? @mcp_host&.prompt_bundle.to_s : ""
        return nil if bundle.empty?

        "Atlas agent runtime\n#{bundle}"
      end

      def close_mcp_host
        return unless defined?(@mcp_host)

        @mcp_host&.close
        remove_instance_variable(:@mcp_host)
      rescue StandardError
        nil
      end

      def export_trajectory!(mission:, run:, budget:)
        updated = Atlas::Mission::MissionRepository.new(@db).find(mission.id) || mission
        report = Atlas::Eval::EvaluateMission.new.call(
          mission: updated,
          budget: budget,
          artifacts: run.blackboard || {}
        )
        scores = report.success? ? trajectory_scores(report.value!) : nil
        Atlas::Eval::ExportTrajectory.new.call(
          session_id: mission.id,
          steps: trajectory_steps(run),
          scores: scores
        )
      rescue StandardError
        nil
      end

      def sync_decisions_graph!(mission:)
        return unless ENV["NEO4J_URI"] && !ENV["NEO4J_URI"].strip.empty?

        project_id = MemoryContextWiring.project_scope(mission).split(":", 2).last
        repo = Atlas::Memory::DecisionsRepository.new(@db)
        graph = Atlas::Memory::DecisionGraphFactory.build
        Atlas::Memory::SyncDecisionsToGraph.new(decisions_repo: repo, graph_store: graph).call(
          project_id: project_id
        )
      rescue StandardError
        nil
      end

      def trajectory_scores(report)
        {
          "mission_id" => report.mission_id.to_s,
          "scores" => report.scores.transform_keys(&:to_s),
          "weighted_total" => report.weighted_total,
          "failure_candidates" => report.failure_candidates
        }
      end

      def trajectory_steps(run)
        run.step_runs.map do |step_id, step|
          content = step.output
          {
            messages: [{ "role" => "assistant", "content" => content, "step_id" => step_id }],
            tool_calls: content.is_a?(Hash) ? [{ "name" => step_id, "result" => content }] : []
          }
        end
      end

      def build_router(llm_provider: nil)
        resolver = Atlas::Router::ResolveModel.new
        classifier = jev_like_classifier
        if classifier.nil?
          return resolver unless llm_provider && resolver.classifier_enabled?

          classifier = Atlas::Router::LlmTaskClassifier.new(
            complete: lambda { |messages:, model:|
              llm_provider.complete(messages: messages, model: model)
            },
            model: resolver.classifier_model
          )
        end
        Atlas::Router::ResolveModel.new(classifier: classifier)
      end

      def jev_like_classifier
        Atlas::Router::DecisionFactory.build_classifier(config_root: Dir.pwd)
      rescue StandardError => e
        warn "[atlas-supervisor] jev-like classifier unavailable: #{e.message}"
        nil
      end

      def wrap_provider(provider, router)
        fallbacks = router.fallback_chain.filter_map do |model|
          next if model.to_s.strip.empty?

          Atlas::Runtime::ProviderFactory.build_for_model(model)
        end
        return provider if fallbacks.empty?

        Atlas::Router::FallbackChain.new(primary: provider, fallbacks: fallbacks)
      end

      def budget_error_from(run)
        run.step_runs.values.map(&:error).find { |error| error.is_a?(Atlas::Types::BudgetExceededError) }
      end

      def notify_complete(mission:, run:)
        @on_complete&.call(
          mission_id: mission.id,
          status: run.status,
          summary: "workflow #{run.workflow_id} #{run.status}"
        )
      rescue StandardError
        nil
      end

      def build_budget_guard(router)
        @budget_guard || Atlas::Router::BudgetGuard.new(config: router.budget_config)
      end

      def build_reload_subscriber(base_registry)
        subscriber = Atlas::Runtime::ReloadSubscriber.new(
          on_reload: lambda do |_kind|
            base_registry.instance_variable_get(:@tools)&.clear
            Atlas::Tools::Core.register_all(base_registry)
          end
        )
        subscriber.subscribe(kind: "tools")
        subscriber
      end

      def run_post_mission_eval(mission:, budget:, run:)
        memory_store = MemoryContextWiring.memory_store(@db)
        pipeline = Atlas::Memory::FailureMemoryPipeline.new(db: @db, memory_store: memory_store)
        artifacts = run.blackboard || {}
        Atlas::Eval::EvaluateMission.new(failure_pipeline: pipeline).call(
          mission: mission,
          budget: budget,
          artifacts: artifacts
        )
      end

      def schedule_memory_jobs!(mission)
        memory_store = MemoryContextWiring.memory_store(@db)
        MemoryContextWiring.schedule_post_mission_memory!(mission: mission, memory_store: memory_store)
      end

      class FallbackProviderStub
        include Atlas::Ports::LlmProvider

        def initialize(model:)
          @model = model
        end

        def complete(messages:, model:, tools: [], stream: false, &block)
          raise Atlas::Router::FallbackChain::ProviderError.new("stub fallback", status: 429)
        end
      end

      def build_stub_llm
        return Atlas::Runtime::ProviderFactory.build if Atlas::Runtime::ProviderFactory.llm_configured?
        return Atlas::Runtime::ProviderFactory.build if Atlas::Runtime::ProviderFactory.dev_mock?

        llm = Atlas::Workflow::StubLlmProvider.new
        llm.register("developer") { { status: :approved, content: "implemented fix" } }
        llm.register("reviewer") { { status: :approved, content: "LGTM" } }
        llm.register("inbox_classifier") { { status: :approved, content: "newsletter and invoice classified" } }
        llm.register("content_writer") { { status: :approved, content: "Draft: Atlas ships workflow adapters." } }
        llm.register("analyst") { { status: :approved, content: "Timeouts dominate failure clusters." } }
        llm
      end
    end
  end
end
