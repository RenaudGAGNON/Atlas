# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "tmpdir"
require "fileutils"
require "yaml"
require "json"

def runtime_events_db
  Sequel.sqlite(":memory:").tap do |database|
    database.create_table(:runtime_events) do
      primary_key :id
      String :session_id, null: false
      String :turn_id, null: false
      String :kind, null: false, text: true
      String :payload, null: false, default: "{}"
      DateTime :occurred_at, null: false
    end
  end
end

RSpec.describe Atlas::Supervisor::SessionEvalLoader do
  it "loads eval from trajectory JSONL" do
    Dir.mktmpdir do |home|
      dir = File.join(home, "export/trajectories")
      FileUtils.mkdir_p(dir)
      File.write(
        File.join(dir, "sess-1.jsonl"),
        JSON.generate(
          "session_id" => "sess-1",
          "scores" => {
            "weighted_total" => 0.82,
            "failure_candidates" => [{ "axis" => "tests", "score" => 0.3, "draft" => "missing tests" }]
          }
        ) + "\n"
      )

      report = described_class.load(session_id: "sess-1", home: home)
      expect(report.weighted_total).to eq(0.82)
      expect(report.failure_candidates).not_to be_empty
    end
  end
end

RSpec.describe Atlas::Supervisor::FailureClusterer do
  let(:db) { runtime_events_db }
  let(:store) do
    Atlas::Runtime::SequelEventStore.new(db).tap do |event_store|
      event_store.append(
        Atlas::Runtime::Events::SpanRecorded.new(
          session_id: "s1",
          turn_id: "t1",
          kind: "llm_round",
          duration_ms: 10,
          tool_call_count: 3
        )
      )
      event_store.append(
        Atlas::Runtime::Events::SpanRecorded.new(
          session_id: "s1",
          turn_id: "t1",
          kind: "llm_round",
          duration_ms: 10,
          tokens_est: 15_000
        )
      )
    end
  end

  it "clusters tool deny and token bloat" do
    store.flush!
    result = described_class.new(event_store: store).call(session_id: "s1")
    expect(result).to be_success
    ids = result.value![:clusters].map(&:pattern_id)
    expect(ids).to include("tool_deny_cluster", "token_bloat")
  end
end

RSpec.describe Atlas::Supervisor::CompositeImprovementAdvisor do
  let(:db) do
    Sequel.sqlite(":memory:").tap { |database| Atlas::Supervisor::ImprovementProposalStore.new(database) }
  end
  let(:store) { Atlas::Supervisor::ImprovementProposalStore.new(db) }
  let(:event_store) { Atlas::Runtime::SequelEventStore.new(runtime_events_db) }

  def metrics(**overrides)
    attrs = {
      session_id: "sess-1",
      counts_by_kind: { "subagent" => 4, "orchestration" => 5, "turn" => 2 },
      duration_p50_ms: 10,
      duration_p95_ms: 40,
      llm_tokens_est: 20_000,
      tool_deny_rate: 0.4,
      subagent_count: 4,
      cost_per_turn_est: 10_000,
      eval_score: 0.8,
      turn_count: 2,
      tools_per_round_mean: 0.0,
      tools_per_round_p95: 0.0,
      tools_per_round_max: 0,
      multi_tool_rounds: 0
    }.merge(overrides)
    Atlas::Runtime::SessionMetricsAggregator::SessionMetrics.new(**attrs)
  end

  it "merges cluster-driven and deterministic proposals" do
    spans_store = Atlas::Runtime::SequelEventStore.new(runtime_events_db)
    3.times do |i|
      spans_store.append(
        Atlas::Runtime::Events::SpanRecorded.new(
          session_id: "sess-1",
          turn_id: "t#{i}",
          kind: "subagent",
          duration_ms: 5
        )
      )
    end
    spans_store.flush!

    advisor = described_class.new(store: store, event_store: spans_store)
    result = advisor.call(metrics: metrics)
    expect(result).to be_success
    kinds = result.value![:proposals].map { |p| p[:kind] }
    expect(kinds).to include("packing.tighten_volatile")
    expect(result.value![:clusters]).not_to be_empty
  end
end

RSpec.describe Atlas::Supervisor::SessionReflection do
  it "writes structured reflection markdown" do
    Dir.mktmpdir do |root|
      reflections = File.join(root, "reflections")
      result = described_class.new(reflections_root: reflections).call(
        session_id: "sess-x",
        role: "developer"
      )
      expect(result).to be_success
      path = result.value![:path]
      expect(File.file?(path)).to be(true)
      body = File.read(path)
      expect(body).to include("What worked")
      expect(body).to include("Pattern to reuse")
    end
  end
end

RSpec.describe Atlas::Supervisor::AdversaryGate do
  it "rejects when validation failed" do
    ENV["ATLAS_IMPROVE_ADVERSARY"] = "1"
    gate = described_class.new
    result = gate.call(
      proposal: { kind: "packing.tighten_volatile", rationale: "test" },
      validation: { validation: { accepted: false } }
    )
    expect(result).to be_failure
  ensure
    ENV.delete("ATLAS_IMPROVE_ADVERSARY")
  end

  it "approves when validation passed" do
    ENV["ATLAS_IMPROVE_ADVERSARY"] = "1"
    gate = described_class.new
    result = gate.call(
      proposal: { kind: "packing.tighten_volatile", rationale: "test", session_id: "s1" },
      validation: { validation: { accepted: true, delta: { task_success_delta: 0.0 } } }
    )
    expect(result).to be_success
    expect(result.value![:verdict]).to eq("APPROVE")
  ensure
    ENV.delete("ATLAS_IMPROVE_ADVERSARY")
  end
end

RSpec.describe Atlas::Supervisor::ImprovementAdvisor do
  let(:db) do
    Sequel.sqlite(":memory:").tap do |database|
      Atlas::Supervisor::ImprovementProposalStore.new(database)
    end
  end
  let(:store) { Atlas::Supervisor::ImprovementProposalStore.new(db) }

  def metrics(**overrides)
    attrs = {
      session_id: "sess-1",
      counts_by_kind: { "subagent" => 4, "orchestration" => 5, "turn" => 2 },
      duration_p50_ms: 10,
      duration_p95_ms: 40,
      llm_tokens_est: 20_000,
      tool_deny_rate: 0.4,
      subagent_count: 4,
      cost_per_turn_est: 10_000,
      eval_score: 0.8,
      turn_count: 2,
      tools_per_round_mean: 0.0,
      tools_per_round_p95: 0.0,
      tools_per_round_max: 0,
      multi_tool_rounds: 0
    }.merge(overrides)
    Atlas::Runtime::SessionMetricsAggregator::SessionMetrics.new(**attrs)
  end

  it "proposes router downshift and packing when costly" do
    result = described_class.new(store: store).call(metrics: metrics)
    expect(result).to be_success
    kinds = result.value![:proposals].map { |p| p[:kind] }
    expect(kinds).to include("router.downshift", "packing.tighten_volatile", "org.reduce_subagent_depth")
  end

  it "promotes failures when eval candidates present" do
    candidates = [{ id: "f1", root_cause: "tests missing", preventive_rule: "always run specs" }]
    result = described_class.new(store: store).call(
      metrics: metrics,
      failure_candidates: candidates
    )
    kinds = result.value![:proposals].map { |p| p[:kind] }
    expect(kinds).to include("memory.promote_failure")
  end
end

RSpec.describe Atlas::Supervisor::ApplyProposal do
  let(:db) { Sequel.sqlite(":memory:") }
  let(:store) { Atlas::Supervisor::ImprovementProposalStore.new(db) }

  it "applies packing override under allowlist" do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "config"))
      File.write(File.join(dir, "config/router.yml"), "router:\n  default_model: openai/gpt-4o\n")
      File.write(File.join(dir, "config/org.yml"), "org:\n  max_subagent_depth: 2\n")

      proposal = store.create!(
        session_id: "s1",
        kind: "packing.tighten_volatile",
        rationale: "test",
        payload: { slots: { tool_results: { budget: 1000, policy: "summarize" } } }
      )
      result = described_class.new(store: store, config_root: dir).call(proposal_id: proposal[:id])
      expect(result).to be_success
      expect(result.value![:status]).to eq("applied")
      path = File.join(dir, ".atlas/overrides/packing.yml")
      expect(File.file?(path)).to be(true)
      data = YAML.safe_load_file(path)
      expect(data["slots"]["tool_results"]["budget"]).to eq(1000)
    end
  end

  it "promotes failure when pipeline injected" do
    memory_store = Atlas::Memory::InMemoryStore.new
    pipeline = Atlas::Memory::FailureMemoryPipeline.new(db: db, memory_store: memory_store)
    Atlas::Memory::FailuresDb.migrate!(db)
    failure = pipeline.capture_failure(
      project_id: "p1",
      task_id: "t1",
      attempt_id: "a1",
      root_cause: "test failure"
    ).value!

    proposal = store.create!(
      session_id: "s1",
      kind: "memory.promote_failure",
      rationale: "promote",
      payload: { failure: { id: failure[:id], preventive_rule: "check tests first" } }
    )
    result = described_class.new(store: store, failure_pipeline: pipeline).call(proposal_id: proposal[:id])
    expect(result).to be_success
  end

  it "rejects informational proposals" do
    proposal = store.create!(
      session_id: "s1",
      kind: "info.high_tool_deny_rate",
      rationale: "info",
      payload: { informational: true }
    )
    result = described_class.new(store: store).call(proposal_id: proposal[:id])
    expect(result).to be_failure
  end
end

RSpec.describe Atlas::Supervisor::ImprovementProposalStore do
  let(:db) { Sequel.sqlite(":memory:") }
  let(:store) { described_class.new(db) }

  it "merges payload on update_payload!" do
    proposal = store.create!(session_id: "s1", kind: "info.test", rationale: "r", payload: { a: 1 })
    updated = store.update_payload!(proposal[:id], validation: { accepted: true })
    expect(updated[:payload][:a]).to eq(1)
    expect(updated[:payload][:validation][:accepted]).to be(true)
  end
end
