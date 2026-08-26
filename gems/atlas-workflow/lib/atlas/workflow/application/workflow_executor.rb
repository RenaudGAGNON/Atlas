# frozen_string_literal: true

require "json"

module Atlas
  module Workflow
    class WorkflowExecutor
      include Atlas::Types::ResultMixin

      # Optional async hook: called when a step needs external resume (human approval, fiber yield).
      AsyncHook = Data.define(:event, :step_id, :payload)

      def initialize(
        handler_registry:,
        llm_provider: nil,
        human_approval: nil,
        condition_evaluator: nil,
        on_async: nil,
        run_turn: nil,
        early_stop_min_score: nil,
        on_step_done: nil
      )
        @handler_registry = handler_registry
        @llm_provider = llm_provider || StubLlmProvider.new
        @human_approval = human_approval || StubHumanApproval.new
        @condition_evaluator = condition_evaluator || ConditionEvaluator.new
        @on_async = on_async
        @run_turn = run_turn
        @early_stop_min_score = early_stop_min_score
        @on_step_done = on_step_done
      end

      def run(workflow:, inputs: {}, blackboard: nil)
        dag_result = DagValidator.validate!(workflow.steps)
        return dag_result if dag_result.failure?

        run = WorkflowRun.new(workflow: workflow, inputs: inputs, blackboard: blackboard)
        run.mark_running!
        continue_run(workflow, run)
      end

      def resume(run:, workflow:, step_id:, human_payload: {})
        step = workflow.step(step_id)
        step_run = run.step_run(step_id)
        unless step && step_run&.waiting_human?
          return failure(Atlas::Types::ValidationError.new("step #{step_id} is not waiting for human"))
        end

        prior = step_run.output
        request_id = prior.is_a?(Hash) ? (prior[:request_id] || prior["request_id"]) : nil
        if request_id
          @human_approval.resolve(request_id: request_id, approved: true, reason: human_payload)
        end

        resolve_human_step(run, step, step_run, human_payload)
        continue_run(workflow, run)
      end

      def continue_run(workflow, run)
        order = DagValidator.topological_sort(workflow.steps)

        loop do
          break if run.failed?

          runnable = runnable_steps(workflow, run, order)
          if runnable.empty?
            if run.waiting_human?
              emit_async(:waiting_human, step_id: waiting_step_id(run), payload: {})
            else
              finalize_run(run)
            end
            break
          end

          runnable.each do |step|
            execute_step(workflow, run, step)
            break if run.failed?
          end
        end

        success(run)
      end

      private

      def runnable_steps(workflow, run, order)
        workflow.steps
                .select { |step| runnable?(step, run) }
                .sort_by { |step| order.index(step.id) || Float::INFINITY }
      end

      def runnable?(step, run)
        step_run = run.step_run(step.id)
        return false unless step_run.pending?

        deps_satisfied?(step, run)
      end

      def deps_satisfied?(step, run)
        step.depends_on.all? do |dep_id|
          dep_run = run.step_run(dep_id)
          next false unless dep_run

          if step.always
            dep_run.terminal?
          else
            dep_run.done? || dep_run.skipped?
          end
        end && !blocked_by_failed_upstream?(step, run)
      end

      def blocked_by_failed_upstream?(step, run)
        return false if step.always

        step.depends_on.any? { |dep_id| run.step_run(dep_id).failed? }
      end

      def execute_step(workflow, run, step)
        step_run = run.step_run(step.id)
        return step_run.mark_skipped!(reason: "when condition false") unless should_run?(step, run)

        step_run.mark_running!
        apply_wait(step)

        result = with_orchestration_span(run, step) { dispatch_step(step, run) }
        handle_step_result(workflow, run, step, step_run, result)
      rescue StandardError => e
        run.step_run(step.id).mark_failed!(error: e)
        apply_on_failure(workflow, run, step)
      end

      def with_orchestration_span(run, step)
        return yield unless defined?(Atlas::Runtime::SpanContext)

        session_id = run.respond_to?(:session_id) ? run.session_id : run.workflow_id.to_s
        Atlas::Runtime::SpanContext.with_child(
          kind: "orchestration",
          session_id: session_id.to_s,
          team: run.respond_to?(:team_id) ? run.team_id : nil,
          role: step.respond_to?(:role) ? step.role : nil
        ) do |span|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          value = yield
          record_orchestration_span(session_id, step, span, started)
          value
        end
      end

      def record_orchestration_span(session_id, step, span, started_at)
        store = Thread.current[:atlas_event_store]
        return unless store && defined?(Atlas::Runtime::Events::SpanRecorded)

        duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).to_i
        store.append(
          Atlas::Runtime::Events::SpanRecorded.new(
            session_id: session_id.to_s,
            turn_id: step.id.to_s,
            kind: "orchestration",
            duration_ms: duration_ms,
            trace_id: span.trace_id,
            span_id: span.span_id,
            parent_span_id: span.parent_span_id,
            team: span.team,
            role: span.role
          )
        )
      rescue StandardError
        nil
      end

      def apply_wait(step)
        return if step.wait.nil? || step.wait.empty?

        seconds = WaitParser.seconds(step.wait)
        return if seconds <= 0
        return unless WaitParser.honor?

        sleep(seconds)
      end

      def should_run?(step, run)
        @condition_evaluator.evaluate(
          step.when_expr,
          blackboard: run.blackboard,
          inputs: run.inputs
        )
      end

      def dispatch_step(step, run)
        case step.type
        when StepType::TOOL then execute_tool(step, run)
        when StepType::AGENT then execute_agent(step, run)
        when StepType::HUMAN then execute_human(step, run)
        when StepType::CONDITION then execute_condition(step, run)
        when StepType::PARALLEL then execute_parallel(step, run)
        else
          failure(Atlas::Types::ValidationError.new("unsupported step type: #{step.type}"))
        end
      end

      def execute_tool(step, run)
        inputs = resolve_inputs(step, run)
        @handler_registry.call(
          step.handler,
          workflow_run: run,
          step: step,
          inputs: inputs
        )
      end

      def execute_agent(step, run)
        inputs = resolve_inputs(step, run)

        if @run_turn
          return @run_turn.call(
            session_id: run.workflow_id,
            user_message: inputs.to_json,
            system_role: step.role
          ).fmap { |payload| normalize_agent_payload(payload) }
        end

        response = @llm_provider.complete(
          messages: [
            { role: :system, content: "role: #{step.role}" },
            { role: :user, content: inputs.to_json }
          ],
          model: "stub"
        )
        success(response)
      end

      def normalize_agent_payload(payload)
        if payload.is_a?(Hash) && payload.key?(:assistant_message)
          { status: :approved, content: payload[:assistant_message] }
        else
          payload
        end
      end

      def execute_human(step, run)
        response = @human_approval.request(
          action: step.prompt || "approve step #{step.id}",
          context: { step_id: step.id, blackboard: run.blackboard }
        )

        if response[:approved]
          success(response)
        else
          run.step_run(step.id).mark_waiting_human!(output: response)
          emit_async(:waiting_human, step_id: step.id, payload: response)
          failure(:waiting_human)
        end
      end

      def execute_condition(step, run)
        if step.handler
          @handler_registry.call(
            step.handler,
            workflow_run: run,
            step: step,
            inputs: resolve_inputs(step, run)
          )
        else
          passed = @condition_evaluator.evaluate(
            step.when_expr,
            blackboard: run.blackboard,
            inputs: run.inputs
          )
          success(passed: passed)
        end
      end

      def execute_parallel(step, run)
        workflow = run.workflow
        arms = step.arms
        outputs = {}

        if Atlas::Runtime::Reactor.async_available?
          Atlas::Runtime::Reactor.run do
            tasks = arms.map do |arm|
              Async do
                child_step = workflow.step(arm)
                raise "parallel arm #{arm} not found" unless child_step

                execute_step(workflow, run, child_step)
                run.step_run(arm)&.output
              end
            end
            arms.zip(tasks.map(&:wait)).each { |arm, out| outputs[arm] = out }
          end
        else
          arms.each do |arm|
            child_step = workflow.step(arm)
            next unless child_step

            execute_step(workflow, run, child_step)
            outputs[arm] = run.step_run(arm)&.output
          end
        end

        success(arms: outputs)
      end

      def handle_step_result(workflow, run, step, step_run, result)
        if result.failure?
          return if result.failure == :waiting_human

          handle_failure_with_retry(workflow, run, step, step_run, result.failure)
          return
        end

        output = result.value!
        if step.agent? && output.is_a?(Hash) && output[:status] == :rejected
          handle_reject(workflow, run, step, step_run, output)
          return
        end

        step_run.mark_done!(output: output)
        write_outputs(step, run, output)
        apply_early_stop!(workflow, run)
      end

      def apply_early_stop!(workflow, run)
        threshold = @early_stop_min_score || workflow.early_stop_min_score
        return if threshold.nil?
        return unless @on_step_done

        decision = @on_step_done.call(run: run, workflow: workflow, threshold: threshold)
        return unless decision == :early_stop

        workflow.steps.each do |pending_step|
          pending_run = run.step_run(pending_step.id)
          next unless pending_run.pending?
          next if pending_step.always

          pending_run.mark_skipped!(reason: "early_stop")
        end
      end

      def handle_failure_with_retry(workflow, run, step, step_run, error)
        if budget_exceeded?(error)
          step_run.mark_failed!(error: error)
          run.mark_failed!
          return
        end

        max_retries = step.retry_policy[:max].to_i
        if step_run.attempt < max_retries
          step_run.reset_for_retry!
          return
        end

        step_run.mark_failed!(error: error)
        apply_on_failure(workflow, run, step)
      end

      def handle_reject(_workflow, run, step, step_run, output)
        cfg = step.on_reject
        unless cfg && cfg[:retry]
          step_run.mark_failed!(error: output)
          return
        end

        target_id = cfg[:retry]
        max_rejects = cfg.fetch(:max, 1)
        run.increment_reject_count!(step.id)

        if run.reject_count(step.id) <= max_rejects
          run.step_run(target_id)&.reset_for_retry!
          step_run.reset_for_retry!
        else
          step_run.mark_failed!(error: output.merge(reason: "on_reject max exceeded"))
        end
      end

      def apply_on_failure(_workflow, run, step)
        target = step.on_failure&.dig(:goto) || step.on_failure&.dig("goto")
        return unless target

        run.step_run(target.to_s)&.reset_for_retry!
      end

      def resolve_human_step(run, step, step_run, payload)
        step_run.mark_running!
        step_run.mark_done!(output: payload)
        write_outputs(step, run, payload)
      end

      def write_outputs(step, run, output)
        return if step.outputs.empty?

        section = step.outputs["section"]
        key = step.outputs["key"] || step.id
        run.write_blackboard(section: section, key: key, value: output)
      end

      def resolve_inputs(step, run)
        step.inputs.to_h do |ref|
          [ref, resolve_ref(ref, run)]
        end
      end

      def resolve_ref(ref, run)
        parts = ref.split(".")
        root = parts.shift
        source = root == "inputs" ? run.inputs : run.blackboard.fetch(root, {})
        parts.reduce(source) { |current, key| current.is_a?(Hash) ? (current[key] || current[key.to_sym]) : nil }
      end

      def finalize_run(run)
        if run.step_runs.values.any?(&:failed?)
          run.mark_failed!
        else
          run.mark_completed!
        end
      end

      def budget_exceeded?(error)
        error.is_a?(Atlas::Types::BudgetExceededError)
      end

      def waiting_step_id(run)
        run.step_runs.values.find(&:waiting_human?)&.step_id
      end

      def emit_async(event, step_id:, payload:)
        return unless @on_async

        @on_async.call(AsyncHook.new(event: event, step_id: step_id, payload: payload))
      end
    end
  end
end
