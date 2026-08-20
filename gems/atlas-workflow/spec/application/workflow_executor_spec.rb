# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Workflow::WorkflowExecutor do
  let(:registry) { Atlas::Workflow::HandlerRegistry.new }
  let(:llm) { Atlas::Workflow::StubLlmProvider.new }
  let(:executor) do
    described_class.new(handler_registry: registry, llm_provider: llm)
  end

  def tool_step(id, depends_on: [], handler: nil, retry_policy: nil, always: false)
    Atlas::Workflow::StepDefinition.new(
      id: id,
      type: :tool,
      depends_on: depends_on,
      handler: handler || "test.#{id}",
      retry_policy: retry_policy,
      always: always
    )
  end

  def agent_step(id, depends_on:, role:, on_reject: nil)
    Atlas::Workflow::StepDefinition.new(
      id: id,
      type: :agent,
      depends_on: depends_on,
      role: role,
      on_reject: on_reject
    )
  end

  describe "#run" do
    it "executes tool steps through the handler registry" do
      calls = []
      registry.register("test.alpha") { |ctx| calls << ctx.step.id }
      registry.register("test.beta") { |_ctx| { ok: true } }

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "linear",
        team: "dev",
        steps: [
          tool_step("alpha"),
          tool_step("beta", depends_on: %w[alpha])
        ]
      )

      result = executor.run(workflow: workflow)
      expect(result).to be_success

      run = result.value!
      expect(calls).to eq(%w[alpha])
      expect(run.step_run("alpha")).to be_done
      expect(run.step_run("beta")).to be_done
      expect(run.completed?).to be(true)
    end

    it "retries failed tool steps up to retry max" do
      attempts = Hash.new(0)
      registry.register("test.flaky") do |_ctx|
        attempts["flaky"] += 1
        raise "boom" if attempts["flaky"] < 3

        { ok: true }
      end

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "retry",
        team: "dev",
        steps: [tool_step("flaky", retry_policy: 2)]
      )

      result = executor.run(workflow: workflow)
      expect(result).to be_success
      expect(attempts["flaky"]).to eq(3)
      expect(result.value!.step_run("flaky")).to be_done
    end

    it "follows on_reject edges for agent steps" do
      implement_attempts = 0
      review_attempts = 0

      llm.register("developer") do
        implement_attempts += 1
        { status: :approved, content: "patch" }
      end
      llm.register("reviewer") do
        review_attempts += 1
        if review_attempts < 2
          { status: :rejected, content: "needs fixes" }
        else
          { status: :approved, content: "lgtm" }
        end
      end

      registry.register("test.push") { { pushed: true } }

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "bmad_loop",
        team: "dev",
        steps: [
          agent_step("implement", depends_on: [], role: "developer"),
          agent_step("review", depends_on: %w[implement], role: "reviewer",
                               on_reject: { "retry" => "implement", "max" => 2 }),
          tool_step("push", depends_on: %w[review], handler: "test.push")
        ]
      )

      result = executor.run(workflow: workflow)
      expect(result).to be_success

      run = result.value!
      expect(implement_attempts).to eq(2)
      expect(review_attempts).to eq(2)
      expect(run.step_run("push")).to be_done
    end

    it "runs always steps after upstream failure" do
      registry.register("test.fail") { raise "fail" }
      registry.register("test.cleanup") { { cleaned: true } }

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "always",
        team: "dev",
        steps: [
          tool_step("fail"),
          tool_step("cleanup", depends_on: %w[fail], handler: "test.cleanup", always: true)
        ]
      )

      result = executor.run(workflow: workflow)
      expect(result).to be_success

      run = result.value!
      expect(run.step_run("fail")).to be_failed
      expect(run.step_run("cleanup")).to be_done
    end

    it "pauses on human steps and resumes with payload" do
      registry.register("test.prep") { { ready: true } }
      registry.register("test.after") { { continued: true } }
      approval = Atlas::Workflow::StubHumanApproval.new(auto_approve: false)
      waiting_executor = described_class.new(
        handler_registry: registry,
        llm_provider: llm,
        human_approval: approval
      )

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "human_gate",
        team: "dev",
        steps: [
          tool_step("prep", handler: "test.prep"),
          Atlas::Workflow::StepDefinition.new(
            id: "approve",
            type: :human,
            depends_on: %w[prep],
            prompt: "Approve release"
          ),
          tool_step("after", depends_on: %w[approve], handler: "test.after")
        ]
      )

      first = waiting_executor.run(workflow: workflow)
      expect(first).to be_success
      run = first.value!
      expect(run.waiting_human?).to be(true)
      expect(run.step_run("approve")).to be_waiting_human
      expect(run.step_run("after")).to be_pending

      resumed = waiting_executor.resume(
        run: run,
        workflow: workflow,
        step_id: "approve",
        human_payload: { "approved" => true, "note" => "ship it" }
      )
      expect(resumed).to be_success
      finished = resumed.value!
      expect(finished.completed?).to be(true)
      expect(finished.step_run("approve")).to be_done
      expect(finished.step_run("approve").output).to include("note" => "ship it")
      expect(finished.step_run("after")).to be_done
    end

    it "short-circuits wait: 48h unless ATLAS_HONOR_WAIT=1" do
      registry.register("test.slow") { |_ctx| { ok: true } }
      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "delayed",
        team: "dev",
        steps: [
          Atlas::Workflow::StepDefinition.new(
            id: "slow",
            type: :tool,
            handler: "test.slow",
            wait: "48h"
          )
        ]
      )

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = executor.run(workflow: workflow)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(result).to be_success
      expect(result.value!.step_run("slow")).to be_done
      expect(elapsed).to be < 2
    end

    it "skips remaining non-always steps on early_stop" do
      registry.register("test.prep") { |_ctx| { notes: "ok" } }
      registry.register("test.extra") { |_ctx| { ran: true } }
      registry.register("test.cleanup") { |_ctx| { cleaned: true } }

      workflow = Atlas::Workflow::WorkflowDefinition.new(
        id: "early",
        team: "dev",
        early_stop_min_score: 0.7,
        steps: [
          tool_step("prep"),
          tool_step("extra", depends_on: %w[prep]),
          tool_step("cleanup", depends_on: %w[extra], always: true)
        ]
      )

      executor = described_class.new(
        handler_registry: registry,
        llm_provider: llm,
        on_step_done: ->(**) { :early_stop }
      )
      result = executor.run(workflow: workflow)
      expect(result).to be_success
      run = result.value!
      expect(run.step_run("prep")).to be_done
      expect(run.step_run("extra")).to be_skipped
      expect(run.step_run("cleanup")).to be_done
      expect(run.completed?).to be(true)
    end
  end
end
