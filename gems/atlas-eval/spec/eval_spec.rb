# frozen_string_literal: true

require "spec_helper"
require "json"
require "tmpdir"

RSpec.describe Atlas::Eval::EvaluateMission do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:store) { Atlas::Memory::SequelMemoryStore.new(db) }
  let(:pipeline) { Atlas::Memory::FailureMemoryPipeline.new(db: db, memory_store: store) }

  def build_mission(status: Atlas::Mission::MissionStatus::COMPLETED)
    step = Atlas::Mission::StepRun.new(
      mission_id: "m-1",
      step_id: "s1",
      step_type: "task",
      status: Atlas::Mission::StepRunStatus::DONE
    )
    Atlas::Mission::Mission.new(
      id: "m-1",
      team_id: "dev",
      objective: "Implement OAuth",
      status: status,
      workflow_id: "oauth",
      constraints: { budget_tokens: 10_000 },
      step_runs: [step]
    )
  end

  it "scores mission and emits failure candidates for low axes" do
    mission = build_mission
    budget = Atlas::Supervisor::BudgetTracker.new(mission_budget: 10_000)
    budget.record_tokens(9_500)

    result = described_class.new(failure_pipeline: pipeline, threshold: 0.6).call(
      mission: mission,
      budget: budget,
      artifacts: { dev: "code only" }
    )

    expect(result).to be_success
    report = result.value!
    expect(report.scores[:tests]).to be < 0.6
    expect(report.failure_candidates).not_to be_empty
  end

  it "scores in-progress artifacts without penalizing remaining steps" do
    score = described_class.progress_score(
      artifacts: { "artifacts" => { "notes" => "tests pass README documentation" } }
    )
    expect(score).to be >= 0.7
  end
end

RSpec.describe Atlas::Eval::ExportAtroposDataset do
  it "transforms trajectory JSONL into Atropos-compatible messages export" do
    Dir.mktmpdir("atlas-atropos") do |dir|
      trajectory = File.join(dir, "m-1.jsonl")
      output = File.join(dir, "m-1-atropos.jsonl")
      File.write(
        trajectory,
        [
          {
            session_id: "m-1",
            turn: 1,
            messages: [{ role: "assistant", content: "implemented oauth", step_id: "dev" }],
            tool_calls: [{ name: "git.commit", result: { ok: true } }],
            scores: nil,
            exported_at: "2026-08-18T00:00:00Z"
          },
          {
            session_id: "m-1",
            turn: nil,
            messages: [],
            tool_calls: [],
            scores: { weighted_total: 0.82, completeness: 1.0 },
            exported_at: "2026-08-18T00:00:01Z"
          }
        ].map { |row| "#{JSON.generate(row)}\n" }.join
      )

      result = described_class.new.call(trajectory_path: trajectory, output_path: output)
      expect(result).to be_success
      expect(result.value!.included).to be(true)
      expect(result.value!.reward).to eq(0.82)

      row = JSON.parse(File.read(output))
      expect(row["schema"]).to eq("atropos.messages.v1")
      expect(row["trajectory_id"]).to eq("m-1")
      expect(row["messages"].first["content"]).to eq("implemented oauth")
      expect(row["tool_calls"].first["name"]).to eq("git.commit")
      expect(row["reward"]).to eq(0.82)
      expect(row["metadata"]["export_only"]).to be(true)
    end
  end

  it "skips export when score is below threshold" do
    Dir.mktmpdir("atlas-atropos-filter") do |dir|
      trajectory = File.join(dir, "m-2.jsonl")
      output = File.join(dir, "m-2-atropos.jsonl")
      File.write(
        trajectory,
        [
          { session_id: "m-2", turn: 1, messages: [{ role: "assistant", content: "x" }], tool_calls: [], scores: nil },
          { session_id: "m-2", turn: nil, messages: [], tool_calls: [], scores: { weighted_total: 0.2 } }
        ].map { |row| "#{JSON.generate(row)}\n" }.join
      )

      result = described_class.new.call(trajectory_path: trajectory, output_path: output, min_score: 0.5)
      expect(result.value!.included).to be(false)
      expect(File.exist?(output)).to be(false)
    end
  end
end

RSpec.describe Atlas::Eval::ExportTrajectory do
  it "writes JSONL turns and scores under ATLAS_HOME" do
    Dir.mktmpdir("atlas-home") do |home|
      path = described_class.new(home: home).call(
        session_id: "m-export",
        steps: [
          { messages: [{ "role" => "assistant", "content" => "hi" }], tool_calls: [{ "name" => "echo" }] }
        ],
        scores: { "completeness" => 1.0, "weighted_total" => 0.8 }
      )

      expect(path).to eq(File.join(home, "export", "trajectories", "m-export.jsonl"))
      rows = File.readlines(path).map { |line| JSON.parse(line) }
      expect(rows.size).to eq(2)
      expect(rows.first).to include("session_id" => "m-export", "turn" => 1)
      expect(rows.first["messages"].first["content"]).to eq("hi")
      expect(rows.last["scores"]).to include("weighted_total" => 0.8)
    end
  end
end
