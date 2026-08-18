# frozen_string_literal: true

require "spec_helper"

RSpec.describe "checkpoint create and resume roundtrip" do
  include_context "mission database"

  let(:workflow_path) { File.expand_path("../../../../examples/workflows/code_issue.yml", __dir__) }
  let(:blackboard) { Atlas::Mission::SequelBlackboardStore.new(db) }

  it "restores mission step states and blackboard after simulated crash" do
    start_result = Atlas::Mission::StartWorkflowRun.new(db).call(
      workflow_path: workflow_path,
      inputs: { "issue_id" => "99" },
      mission_id: "mission-crash-test"
    )
    mission = start_result.value![:mission]
    workflow = start_result.value![:workflow]

    Atlas::Mission::UpdateBlackboard.new(blackboard_store: blackboard).call(
      mission_id: mission.id,
      section: "artifacts",
      key: "branch",
      value: { name: "feature/oauth" }
    )

    Atlas::Mission::AdvanceStep.new(db).call(mission_id: mission.id, step_id: "workdir")
    Atlas::Mission::CompleteStep.new(db).call(
      mission_id: mission.id,
      step_id: "workdir",
      output: { path: "/tmp/work" }
    )

    checkpoint_result = Atlas::Mission::CreateCheckpoint.new(db, blackboard_store: blackboard).call(
      mission_id: mission.id,
      runtime_cursor: { session_ids: { implement: "sess-abc" } },
      cost_tokens: 12_345
    )
    checkpoint = checkpoint_result.value!

    db[:step_runs].where(mission_id: mission.id.to_s).update(status: "failed")
    db[:blackboard_entries].where(mission_id: mission.id.to_s).delete

    resume_result = Atlas::Mission::ResumeFromCheckpoint.new(
      db,
      blackboard_store: blackboard
    ).call(
      mission_id: mission.id,
      checkpoint_id: checkpoint.id,
      workflow: workflow
    )

    expect(resume_result).to be_success
    restored = resume_result.value!
    expect(restored[:mission].step_run("workdir").done?).to be true
    expect(restored[:mission].step_run("clone").pending?).to be true

    snapshot = blackboard.snapshot(mission_id: mission.id)
    expect(snapshot.dig("artifacts", "branch", "value")).to eq({ "name" => "feature/oauth" })

    workflow_run = restored[:workflow_run]
    expect(workflow_run).to be_a(Atlas::Workflow::WorkflowRun)
    expect(workflow_run.step_run("workdir").done?).to be true
  end
end
