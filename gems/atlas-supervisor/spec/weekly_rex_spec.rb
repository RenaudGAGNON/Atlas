# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "tmpdir"
require "fileutils"
require "time"

RSpec.describe Atlas::Supervisor::WeeklyActivityDigest do
  let(:db) do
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
  let(:store) { Atlas::Runtime::SequelEventStore.new(db) }

  it "aggregates sessions in the time window" do
    now = Time.now.utc
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "a", turn_id: "t1", kind: "llm_round",
        duration_ms: 10, tokens_est: 9_000, tool_call_count: 1
      )
    )
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "b", turn_id: "t2", kind: "llm_round",
        duration_ms: 12, tokens_est: 2_000, tool_call_count: 0
      )
    )
    store.flush!
    db[:runtime_events].update(occurred_at: now - 3600)

    result = described_class.new(event_store: store).call(days: 7)
    expect(result).to be_success
    digest = result.value!
    expect(digest.session_count).to eq(2)
    expect(digest.total_tokens_est).to eq(11_000)
    expect(digest.suggestions).not_to be_empty
    expect(digest.suggestions.map { |s| s[:axis] }).to include("anticipation")
  end
end

RSpec.describe Atlas::Supervisor::RexReportBuilder do
  it "builds a markdown report with three axes" do
    digest = Atlas::Supervisor::WeeklyActivityDigest::Digest.new(
      since: Time.now.utc - 86_400,
      until_time: Time.now.utc,
      session_count: 2,
      total_tokens_est: 11_000,
      avg_cost_per_turn: 5_500,
      total_subagents: 1,
      counts_by_kind: { "llm_round" => 4, "tool" => 2 },
      top_roles: {},
      sessions: [{ session_id: "a", tokens: 100, cost_per_turn: 50 }],
      suggestions: [
        { axis: "context_cost", title: "Pack", detail: "tighten", kind: "packing.tighten_volatile" },
        { axis: "automation", title: "Auto", detail: "scripts", kind: "info.automate_repetitive_tools" },
        { axis: "anticipation", title: "Ask", detail: "clarify", kind: "info.anticipate_followups" }
      ]
    )
    result = described_class.new.call(digest: digest, week_label: "2026-W34")
    expect(result).to be_success
    md = result.value![:markdown]
    expect(md).to include("Construction de contexte")
    expect(md).to include("Automatisation")
    expect(md).to include("Anticipation")
  end
end

RSpec.describe Atlas::Supervisor::RexPrPublisher do
  it "writes report and dry-runs without git" do
    Dir.mktmpdir do |dir|
      result = described_class.new(repo_root: dir).call(
        markdown: "# REX\n",
        week_label: "2026-W34",
        suggestions: [{ title: "Pack", kind: "packing.tighten_volatile", detail: "x" }],
        dry_run: true
      )
      expect(result).to be_success
      path = File.join(dir, "docs/rex/2026-W34.md")
      expect(File.file?(path)).to be(true)
      expect(result.value![:pr_url]).to be_nil
      expect(result.value![:pr_body]).to include("Pack")
    end
  end
end

RSpec.describe Atlas::Supervisor::RunWeeklyRex do
  it "runs end-to-end in dry-run with empty window" do
    Dir.mktmpdir do |dir|
      db = Sequel.sqlite(":memory:")
      db.create_table(:runtime_events) do
        primary_key :id
        String :session_id, null: false
        String :turn_id, null: false
        String :kind, null: false, text: true
        String :payload, null: false, default: "{}"
        DateTime :occurred_at, null: false
      end
      result = described_class.new(db: db, repo_root: dir).call(days: 7, dry_run: true, no_llm: true)
      expect(result).to be_success
      expect(result.value![:publish][:dry_run]).to be(true)
      expect(File.file?(result.value![:publish][:path])).to be(true)
    end
  end
end

RSpec.describe Atlas::Supervisor::CronScheduler do
  it "applies weekly cooldown after fire" do
    db = Sequel.sqlite(":memory:")
    fired = []
    run_workflow = lambda { |workflow_path:, inputs:| fired << workflow_path }
    scheduler = described_class.new(db: db, run_workflow: run_workflow, scan_paths: [])
    entry = { path: "/tmp/weekly_rex.yml", cron: "0 9 * * 1" }
    expect(scheduler.send(:due?, entry)).to be(true)
    scheduler.send(:mark_fired!, entry)
    expect(scheduler.send(:due?, entry)).to be(false)
  end
end
