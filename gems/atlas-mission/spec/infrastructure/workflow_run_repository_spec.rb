# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Mission::WorkflowRunRepository do
  include_context "mission database"

  let(:workflow_path) { File.expand_path("../../../../examples/workflows/code_issue.yml", __dir__) }
  let(:repo) { described_class.new(db) }

  it "roundtrips workflow run state through persistence" do
    start = Atlas::Mission::StartWorkflowRun.new(db, run_repo: repo).call(
      workflow_path: workflow_path,
      mission_id: "wf-roundtrip"
    )
    mission = start.value![:mission]
    workflow = start.value![:workflow]
    run = start.value![:workflow_run]

    run.step_run("workdir").mark_running!
    run.step_run("workdir").mark_done!(output: { path: "/tmp/x" })
    run.write_blackboard(section: "artifacts", key: "workdir", value: { path: "/tmp/x" })

    repo.save!(mission: mission, run: run)

    loaded = repo.load!(mission_id: mission.id, workflow: workflow)
    expect(loaded.step_run("workdir").done?).to be true
    expect(loaded.blackboard.dig("artifacts", "workdir")).to eq({ "path" => "/tmp/x" })
  end
end
