# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "fileutils"
require "tmpdir"

RSpec.describe Atlas::Supervisor::CronParser do
  it "matches 5-field expressions" do
    time = Time.utc(2026, 9, 14, 9, 0, 0) # Monday
    expect(described_class.due?("0 9 * * 1", time: time)).to be(true)
    expect(described_class.due?("0 9 * * 2", time: time)).to be(false)
    expect(described_class.due?("*/15 * * * *", time: Time.utc(2026, 9, 14, 10, 30, 0))).to be(true)
  end
end

RSpec.describe Atlas::Supervisor::ScheduleExpr do
  it "infers kind and evaluates at/every/cron" do
    expect(described_class.infer_kind("0 9 * * 1")).to eq("cron")
    expect(described_class.infer_kind("20m")).to eq("at")
    expect(described_class.parse_duration("1h")).to eq(3600)

    at = described_class.new(kind: "at", expr: Time.utc(2026, 9, 17, 8, 0, 0).iso8601)
    expect(at.due?(now: Time.utc(2026, 9, 17, 8, 1, 0))).to be(true)
    expect(at.due?(now: Time.utc(2026, 9, 17, 7, 0, 0))).to be(false)
    expect(at.due?(now: Time.utc(2026, 9, 17, 9, 0, 0), last_run_at: Time.utc(2026, 9, 17, 8, 0, 0))).to be(false)

    every = described_class.new(kind: "every", expr: "1h")
    created = Time.utc(2026, 9, 17, 7, 0, 0)
    expect(every.due?(now: Time.utc(2026, 9, 17, 7, 30, 0), created_at: created)).to be(false)
    expect(every.due?(now: Time.utc(2026, 9, 17, 8, 0, 0), created_at: created)).to be(true)
  end
end

RSpec.describe Atlas::Supervisor::ScheduledJobStore do
  it "persists agent jobs and marks one-shot complete as done" do
    db = Sequel.sqlite(":memory:")
    store = described_class.new(db: db)
    job = store.add!(
      name: "reminder",
      schedule_kind: "at",
      schedule_expr: "1s",
      payload_kind: "agent",
      payload: { "message" => "ping", "agent" => "developer" }
    )
    expect(job[:id]).not_to be_nil
    expect(job[:schedule_kind]).to eq("at")
    expect(Atlas::Supervisor::ScheduleExpr.iso8601?(job[:schedule_expr])).to be(true)

    store.mark_completed!(job[:id])
    done = store.get(job[:id])
    expect(done[:enabled]).to be(false)
    expect(done[:phase]).to eq("done")
  end
end

RSpec.describe Atlas::Supervisor::CronScheduler do
  it "recovers missed jobs and auto-disables after failures" do
    db = Sequel.sqlite(":memory:")
    fired = []
    run_workflow = lambda { |workflow_path:, inputs:| fired << workflow_path }
    scheduler = described_class.new(db: db, run_workflow: run_workflow, scan_paths: [])
    entry = { path: "/tmp/job.yml", cron: "* * * * *" }

    expect(scheduler.recover_missed!).to eq([]) # no scanned paths / no due jobs
    scheduler.send(:run_entry!, entry, phase: "missed_recovery")
    expect(fired).to include("/tmp/job.yml")

    failing = described_class.new(
      db: db,
      run_workflow: ->(**_) { raise "boom" },
      scan_paths: []
    )
    10.times { failing.send(:run_entry!, entry, phase: "scheduled") }
    row = db[:cron_runs][id: failing.send(:cron_key, entry)]
    expect(row[:disabled]).to be_truthy
    expect(row[:failure_count]).to be >= 10
  end

  it "ticks persisted scheduled agent jobs" do
    db = Sequel.sqlite(":memory:")
    agent_runs = []
    run_agent = ->(job) { agent_runs << job[:payload]["message"] }
    scheduler = described_class.new(
      db: db,
      run_workflow: ->(**_) {},
      run_agent: run_agent,
      scan_paths: []
    )
    job = scheduler.job_store.add!(
      name: "ping",
      schedule_kind: "at",
      schedule_expr: (Time.now.utc - 60).iso8601,
      payload_kind: "agent",
      payload: { "message" => "hello-scheduled" }
    )
    scheduler.tick
    expect(agent_runs).to include("hello-scheduled")
    expect(scheduler.job_store.get(job[:id])[:phase]).to eq("done")
  end

  it "runs workflow scheduled jobs" do
    db = Sequel.sqlite(":memory:")
    fired = []
    scheduler = described_class.new(
      db: db,
      run_workflow: ->(workflow_path:, inputs:) { fired << workflow_path },
      scan_paths: []
    )
    scheduler.job_store.add!(
      name: "wf",
      schedule_kind: "every",
      schedule_expr: "1s",
      payload_kind: "workflow",
      payload: { "workflow_path" => "/tmp/demo.yml" }
    )
    id = db[:scheduled_jobs].first[:id]
    db[:scheduled_jobs].where(id: id).update(created_at: Time.now.utc - 120)
    scheduler.tick
    expect(fired).to include("/tmp/demo.yml")
  end
end

RSpec.describe Atlas::Tools::SecretRefResolver do
  it "replaces placeholders with opaque SecretRef handles" do
    broker = Atlas::Tools::CredentialBrokers::EnvBroker.new(allowed_scopes: ["git:repo-write"])
    ENV["GITHUB_TOKEN"] = "secret-token-value"
    resolver = described_class.new(broker: broker, agent_id: "dev", session_id: "s1")
    out = resolver.resolve_params({ "token" => "{{secret:git:repo-write}}" })
    expect(out["token"]).to be_a(Atlas::Types::SecretRef)
    expect(out["token"].to_s).to eq("{{secret:git:repo-write}}")
    expect(out["token"].to_s).not_to include("secret-token-value")
  ensure
    ENV.delete("GITHUB_TOKEN")
  end
end

RSpec.describe Atlas::Supervisor::ToolStagingStore do
  it "stages and promotes skills" do
    Dir.mktmpdir do |dir|
      skill_dir = File.join(dir, "demo-skill")
      FileUtils.mkdir_p(skill_dir)
      File.write(File.join(skill_dir, "SKILL.md"), "# Demo\n\nDo the thing.\n")
      store = described_class.new(config_root: dir)
      item = store.stage_skill!(source_dir: skill_dir)
      expect(item.kind).to eq("skill")
      result = store.promote!(item)
      expect(File).to exist(File.join(dir, ".atlas/skills/demo-skill/SKILL.md"))
      expect(store.promoted_registry["skills"].map { |s| s["name"] }).to include("demo-skill")
      expect(result[:target]).to include("demo-skill")
    end
  end
end

RSpec.describe Atlas::Runtime::SharedWorkspaceStore do
  it "supports create, turn lock, and handoff" do
    store = described_class.new
    ws = store.create!(project_slug: "atlas", team_id: "dev", owner_id: "alice")
    lock = store.acquire_turn!(workspace_id: ws[:id], user_id: "alice")
    expect(lock[:ok]).to be(true)
    denied = store.acquire_turn!(workspace_id: ws[:id], user_id: "bob")
    expect(denied[:ok]).to be(false)
    handed = store.handoff!(workspace_id: ws[:id], to_user: "bob", from_user: "alice")
    expect(handed[:members].find { |m| m.role == "owner" }.user_id).to eq("bob")
  end

  it "applies memory ACL by member role" do
    store = described_class.new
    ws = store.create!(project_slug: "atlas", team_id: "dev", owner_id: "alice")
    store.add_member!(workspace_id: ws[:id], user_id: "carol", role: "viewer")
    viewer_scopes = store.memory_scopes_for(workspace_id: ws[:id], user_id: "carol")
    owner_scopes = store.memory_scopes_for(workspace_id: ws[:id], user_id: "alice")
    expect(viewer_scopes.size).to eq(1)
    expect(owner_scopes.size).to eq(3)
    expect(store.can_write?(workspace_id: ws[:id], user_id: "carol")).to be(false)
    expect(store.can_write?(workspace_id: ws[:id], user_id: "alice")).to be(true)
  end
end

RSpec.describe "desktop tools" do
  it "registers desktop tools and denies under NullDriver" do
    registry = Atlas::Tools::Boot.default_registry(
      granted_capabilities: Atlas::Tools::Capabilities::ALL,
      shell_approval: Atlas::Tools::ShellApproval::AutoApprove.new
    )
    names = registry.list.map { |t| t.is_a?(Hash) ? (t[:name] || t["name"]) : t.to_s }
    expect(names.join).to include("desktop")
    result = registry.dispatch("desktop_screenshot", arguments: {})
    expect(result).not_to be_nil
  end
end

RSpec.describe Atlas::Tools::Desktop::NullDriver do
  it "reports unavailable" do
    driver = described_class.new
    expect(driver.available?).to be(false)
    expect(driver.screenshot[:ok]).to be(false)
  end
end

RSpec.describe Atlas::CLI::Doctor do
  it "builds a repair plan in dry-run" do
    result = described_class.repair(dry_run: true)
    expect(result[:dry_run]).to be(true)
    expect(result[:plan]).to be_an(Array)
  end
end

RSpec.describe Atlas::Team::AgentDefinition do
  it "exposes cross_conversation memory flag" do
    agent = described_class.new(id: "a", role: "architect", memory: { "cross_conversation" => true })
    expect(agent.cross_conversation?).to be(true)
  end
end
