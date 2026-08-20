# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe Atlas::Supervisor::RunWorkflow do
  include_context "mission database"

  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:workflow_path) { File.join(config_root, "examples/workflows/code_issue.yml") }
  let(:repo_path) { File.expand_path("../../../../tmp/test-repo", __dir__) }

  before do
    FileUtils.mkdir_p(repo_path)
    system("git", "-C", repo_path, "init", out: File::NULL, err: File::NULL)
    system("git", "-C", repo_path, "config", "user.email", "test@atlas.local", out: File::NULL)
    system("git", "-C", repo_path, "config", "user.name", "Atlas Test", out: File::NULL)
    File.write(File.join(repo_path, "README.md"), "# test\n")
    system("git", "-C", repo_path, "add", ".", out: File::NULL)
    system("git", "-C", repo_path, "commit", "-m", "init", out: File::NULL, err: File::NULL)
  end

  after do
    FileUtils.rm_rf(repo_path)
  end

  it "runs code_issue workflow end-to-end with persistence roundtrip" do
    llm = Atlas::Workflow::StubLlmProvider.new
    llm.register("developer") { { status: :approved, content: "implemented fix" } }
    llm.register("reviewer") { { status: :approved, content: "LGTM" } }

    supervisor = described_class.new(db, team_registry: team_registry)
    result = supervisor.call(
      workflow_path: workflow_path,
      team_id: "dev",
      inputs: {
        "issue_id" => "42",
        "repo_url" => repo_path,
        "branch_prefix" => "feature/"
      },
      llm_provider: llm
    )

    expect(result).to be_success
    payload = result.value!
    run = payload[:workflow_run]
    expect(run.completed?).to be(true)
    expect(run.step_run("workdir")).to be_done
    expect(run.step_run("clone")).to be_done
    expect(run.step_run("implement")).to be_done
    expect(run.step_run("review")).to be_done
    expect(run.step_run("push")).to be_done
    expect(run.step_run("cleanup")).to be_done

    reloaded = Atlas::Mission::WorkflowRunRepository.new(db).load!(
      mission_id: payload[:mission].id,
      workflow: payload[:workflow]
    )
    expect(reloaded.completed?).to be(true)
    expect(reloaded.step_run("clone")).to be_done
  end

  it "stops cleanly when BudgetGuard trips" do
    llm = Atlas::Workflow::StubLlmProvider.new
    llm.register("developer") { { status: :approved, content: "implemented fix" } }
    llm.register("reviewer") { { status: :approved, content: "LGTM" } }
    guard = Atlas::Router::BudgetGuard.new(config: { "max_tokens" => 100 })

    supervisor = described_class.new(db, team_registry: team_registry, budget_guard: guard)
    result = supervisor.call(
      workflow_path: workflow_path,
      team_id: "dev",
      inputs: {
        "issue_id" => "42",
        "repo_url" => repo_path,
        "branch_prefix" => "feature/"
      },
      llm_provider: llm
    )

    expect(result).to be_failure
    expect(result.failure).to be_a(Atlas::Types::BudgetExceededError)
  end

  it "persists waiting_human and resumes via HumanApproval" do
    allow(Atlas::Tools::WorkflowHandlers).to receive(:register_all) do |handler_registry|
      handler_registry.register("test.prep") { { ready: true } }
      handler_registry.register("test.after") { { continued: true } }
      handler_registry
    end

    workflow_file = File.join(Dir.mktmpdir, "human.yml")
    File.write(workflow_file, <<~YAML)
      workflow:
        id: human_gate
        team: dev
        steps:
          - id: prep
            type: tool
            handler: test.prep
          - id: approve
            type: human
            depends_on: [prep]
            prompt: "Approve"
          - id: after
            type: tool
            depends_on: [approve]
            handler: test.after
    YAML

    supervisor = described_class.new(db, team_registry: team_registry)
    first = supervisor.call(workflow_path: workflow_file, team_id: "dev")
    expect(first).to be_success
    run = first.value![:workflow_run]
    mission = first.value![:mission]
    expect(run.waiting_human?).to be(true)
    expect(run.step_run("approve")).to be_waiting_human

    resumed = supervisor.call(
      workflow_path: workflow_file,
      mission_id: mission.id,
      resume_step: "approve",
      human_payload: { "approved" => true }
    )
    expect(resumed).to be_success
    finished = resumed.value![:workflow_run]
    expect(finished.completed?).to be(true)
    expect(finished.step_run("after")).to be_done
  end

  it "early-stops remaining steps when eval progress score meets YAML threshold" do
    allow(Atlas::Tools::WorkflowHandlers).to receive(:register_all) do |handler_registry|
      handler_registry.register("test.prep") { { notes: "tests pass README documentation" } }
      handler_registry.register("test.extra") { { ran: true } }
      handler_registry.register("test.cleanup") { { cleaned: true } }
      handler_registry
    end

    workflow_file = File.join(Dir.mktmpdir, "early.yml")
    File.write(workflow_file, <<~YAML)
      workflow:
        id: early_stop_demo
        team: dev
        early_stop:
          min_score: 0.7
        steps:
          - id: prep
            type: tool
            handler: test.prep
            outputs:
              section: artifacts
              key: notes
          - id: extra
            type: tool
            depends_on: [prep]
            handler: test.extra
          - id: cleanup
            type: tool
            depends_on: [extra]
            handler: test.cleanup
            always: true
    YAML

    supervisor = described_class.new(db, team_registry: team_registry)
    result = supervisor.call(workflow_path: workflow_file, team_id: "dev")
    expect(result).to be_success
    run = result.value![:workflow_run]
    expect(run.step_run("prep")).to be_done
    expect(run.step_run("extra")).to be_skipped
    expect(run.step_run("cleanup")).to be_done
    expect(run.completed?).to be(true)
  end
end
