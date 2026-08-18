# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "json"
require "tmpdir"

RSpec.describe "adapter workflows via Supervisor" do
  include_context "mission database"

  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:atlas_home) { Dir.mktmpdir("atlas-home") }
  let(:supervisor) { Atlas::Supervisor::RunWorkflow.new(db, team_registry: team_registry) }

  around do |example|
    previous_home = ENV["ATLAS_HOME"]
    previous_root = ENV["ATLAS_ROOT"]
    ENV["ATLAS_HOME"] = atlas_home
    ENV["ATLAS_ROOT"] = config_root
    example.run
  ensure
    ENV["ATLAS_HOME"] = previous_home
    ENV["ATLAS_ROOT"] = previous_root
    FileUtils.rm_rf(atlas_home)
  end

  def stub_llm
    llm = Atlas::Workflow::StubLlmProvider.new
    llm.register("inbox_classifier") { { status: :approved, content: "classified" } }
    llm.register("content_writer") { { status: :approved, content: "Draft post" } }
    llm.register("analyst") { { status: :approved, content: "timeout cluster" } }
    llm
  end

  it "runs gmail_triage end-to-end against a fixture mailbox" do
    mailbox = File.join(config_root, "examples/fixtures/mailbox")
    result = supervisor.call(
      workflow_path: File.join(config_root, "examples/workflows/gmail_triage.yml"),
      inputs: { "mailbox_path" => mailbox },
      llm_provider: stub_llm
    )

    expect(result).to be_success
    run = result.value![:workflow_run]
    expect(run.completed?).to be(true)
    expect(run.step_run("connect")).to be_done
    expect(run.step_run("fetch")).to be_done
    expect(run.step_run("filter")).to be_done
    expect(run.step_run("triage")).to be_done
    expect(run.step_run("user_actions")).to be_skipped
    expect(run.blackboard.dig("decisions", "needs_user_action")).to be(false)
    expect(run.blackboard.dig("gmail", "unread").size).to eq(2)
  end

  it "runs content_publish_loop with wait: 48h short-circuited" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = supervisor.call(
      workflow_path: File.join(config_root, "examples/workflows/content_publish_loop.yml"),
      team_id: "marketing",
      llm_provider: stub_llm
    )
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    expect(result).to be_success
    run = result.value![:workflow_run]
    expect(run.completed?).to be(true)
    expect(run.step_run("publish")).to be_done
    expect(run.step_run("collect")).to be_done
    expect(run.step_run("compare")).to be_done
    expect(run.blackboard.dig("metrics", "underperform")).to be(true)
    expect(elapsed).to be < 5
  end

  it "runs observability_feedback_loop and writes a trajectory JSONL" do
    result = supervisor.call(
      workflow_path: File.join(config_root, "examples/workflows/observability_feedback_loop.yml"),
      team_id: "improvement",
      llm_provider: stub_llm
    )

    expect(result).to be_success
    run = result.value![:workflow_run]
    expect(run.completed?).to be(true)
    expect(run.step_run("ingest")).to be_done
    expect(run.step_run("aggregate")).to be_done
    expect(run.step_run("export")).to be_done
    obs_path = run.blackboard.dig("obs", "export", "path")
    expect(obs_path).to include("export/trajectories")
    expect(File.file?(obs_path)).to be(true)

    mission_id = result.value![:mission].id.to_s
    exported = File.join(atlas_home, "export", "trajectories", "#{mission_id}.jsonl")
    expect(File.file?(exported)).to be(true)
    lines = File.readlines(exported).map { |line| JSON.parse(line) }
    expect(lines.first).to include("session_id" => mission_id)
    expect(lines.last).to include("scores")
    expect(lines.last["scores"]).to include("weighted_total")
  end
end
