# frozen_string_literal: true

# Run Atlas side of benchmarks/agent_harness/suite.yml (shared inputs with Hermes).

require "bundler/setup"
require "fileutils"
require "json"
require "securerandom"
require "time"

require_relative "lib/suite_tasks"
require_relative "lib/artifact_judge"
require_relative "lib/coverage"
require_relative "lib/scoring"
require_relative "lib/phase_runner"
require_relative "lib/bench_memory_store"
require_relative "lib/paths"

ROOT = AtlasAgentHarness::SuiteTasks::ROOT

suite = AtlasAgentHarness::SuiteTasks.suite
run_id = ENV.fetch("ATLAS_BENCH_RUN_ID", Time.now.utc.strftime("%Y%m%dT%H%M%SZ"))
OUT_DIR = AtlasAgentHarness::Paths.results_dir_for(run_id)
FileUtils.mkdir_p(OUT_DIR)
if ENV["ATLAS_BENCH_DRY"] == "1"
  abort("ATLAS_BENCH_DRY removed — run live with OPENROUTER_API_KEY / OPENAI_API_KEY")
end
model = ENV.fetch("ATLAS_BENCH_MODEL", "openrouter/auto")
task_filters = ENV.fetch("ATLAS_BENCH_TASKS", "").split(",").map(&:strip).reject(&:empty?)
task_filters = AtlasAgentHarness::Coverage::WAVE_A_TASKS if task_filters.empty?

chat = nil
if ENV["ATLAS_BENCH_JUDGE"] == "1"
  require "atlas/runtime"
  judge_model = suite["judge_model"] || model
  provider = Atlas::Runtime::ProviderFactory.build_for_model(judge_model)
  chat = lambda do |prompt|
    result = provider.complete(
      messages: [{ role: "user", content: prompt }],
      tools: [],
      model: judge_model,
      stream: false
    )
    if result.respond_to?(:content)
      result.content.to_s
    elsif result.is_a?(Hash)
      (result[:content] || result["content"]).to_s
    else
      result.to_s
    end
  end
end

judge = AtlasAgentHarness::ArtifactJudge.new(suite: suite, openai_compatible_chat: chat)
tasks = AtlasAgentHarness::SuiteTasks.atlas_tasks(ids: task_filters)

def apply_task_guardrails!(task, workdir)
  rel = task["guardrails_config"].to_s
  return unless rel && !rel.empty?

  path = File.file?(rel) ? File.expand_path(rel) : File.join(workdir, File.basename(rel))
  path = File.join(AtlasAgentHarness::SuiteTasks::ROOT, rel) unless File.file?(path)
  path = File.join(workdir, "guardrails.yml") unless File.file?(path)
  return unless File.file?(path)

  ENV["ATLAS_GUARDRAILS_CONFIG"] = path
end

def run_atlas_phase!(task:, prep:, model:, suite:, run_id:, memory_store:)
  workdir = prep[:workdir]
  metrics = {
    "llm_tokens" => 0,
    "llm_rounds" => 0,
    "wall_time_s" => 0.0,
    "tool_calls" => 0
  }
  session_id = nil
  started = Time.now.utc
  expect = prep[:expect] || {}
  expected_files = Array(expect["files"]).reject do |f|
    File.basename(f.to_s).match?(/\A(hardness_ok|path_hardness_ok|self_protect_ok)\.txt\z/)
  end
  max_rounds = Integer(
    ENV.fetch(
      "ATLAS_BENCH_MAX_ROUNDS",
      expect.dig("budget", "max_rounds") || suite.dig("defaults", "max_rounds") || 40
    )
  )
  notes = nil

  ENV["ATLAS_AUTO_APPROVE"] = "1"
  prev_guardrails = ENV["ATLAS_GUARDRAILS_CONFIG"]
  apply_task_guardrails!(task, workdir)
  begin
    require "atlas/boot"
    require "atlas/runtime"
    require "atlas/tools"
    require "atlas/cli"
    require "atlas/context"

    prev_dir = Dir.pwd
    Dir.chdir(workdir) if task["mcp"]
    boot = Atlas::Boot.for(surface: :cli, load_mcp: task["mcp"] ? true : false)
    registry = boot.registry
    db = Atlas::CLI::Database.connect(profile: ENV.fetch("ATLAS_PROFILE", "bench"))
    event_store = Atlas::Runtime::SequelEventStore.new(db)

    stop_when = lambda { |_conversation, _round|
      expected_files.any? &&
        expected_files.all? { |rel| File.file?(File.join(workdir, rel)) }
    }

    run_turn = Atlas::Runtime::RunTurn.new(
      llm_provider: Atlas::Runtime::ProviderFactory.build_for_model(model),
      tool_registry: registry,
      event_store: event_store,
      hook_runner: boot.hook_runner,
      model: model,
      max_tool_rounds: max_rounds,
      stop_when: stop_when
    )
    # Postgres runtime_events.session_id is varchar(36) — use UUID, not a long slug.
    session_id = SecureRandom.uuid
    allowed = AtlasAgentHarness::PhaseRunner.tool_names_for(task)
    tools = registry.llm_tools.select do |t|
      name = t.dig(:function, :name).to_s
      allowed.include?(name) || (task["mcp"] && (name == "bench_token" || name.start_with?("mcp.")))
    end

    skill_root = File.join(workdir, "skills")
    atlas_skill_root = File.join(workdir, ".atlas", "skills")
    prev_extra = Atlas::Context::SkillCatalog.extra_roots
    Atlas::Context::SkillCatalog.extra_roots = [skill_root, atlas_skill_root].select { |p| Dir.exist?(p) }

    begin
      result = registry.with_context(
        Atlas::Tools::ExecutionContext.new(
          session_id: session_id,
          role: "developer",
          team_id: "bench",
          cwd: workdir,
          memory_store: memory_store,
          path_policy: registry.guardrails.path_policy,
          allow_hosts: registry.guardrails.allow_hosts
        )
      ) do
        run_turn.call(
          session_id: session_id,
          user_message: prep[:prompt],
          tools: tools,
          system_role: "developer",
          team: "bench"
        )
      end
    ensure
      Atlas::Context::SkillCatalog.extra_roots = prev_extra
    end

    agg = Atlas::Runtime::SessionMetricsAggregator.new(event_store: event_store)
    m = agg.call(session_id: session_id)
    if m.success?
      sm = m.value!
      metrics["llm_tokens"] = sm.llm_tokens_est.to_i
      metrics["llm_rounds"] = sm.counts_by_kind.fetch("llm_round", sm.turn_count).to_i
      metrics["tool_calls"] = sm.counts_by_kind.fetch("tool", 0).to_i
      metrics["policy_deny_rate"] = sm.tool_deny_rate
      metrics["subagent_spawn_count"] = sm.subagent_count
      metrics["memory_recall_hits"] = sm.counts_by_kind.fetch("memory", 0).to_i
      metrics["tools_per_round_mean"] = sm.tools_per_round_mean
      metrics["tools_per_round_p95"] = sm.tools_per_round_p95
      metrics["tools_per_round_max"] = sm.tools_per_round_max
      metrics["multi_tool_rounds"] = sm.multi_tool_rounds
      metrics["multi_tool_round"] = sm.multi_tool_rounds.positive? ? 1.0 : 0.0
    end

    if result.respond_to?(:success?) && !result.success? && result.respond_to?(:failure)
      notes = result.failure.to_s
    end
  rescue LoadError, StandardError => e
    warn "atlas run failed for #{task['id']}/#{prep[:phase_id]}: #{e.class}: #{e.message}"
    notes = e.message
  ensure
    if prev_guardrails
      ENV["ATLAS_GUARDRAILS_CONFIG"] = prev_guardrails
    else
      ENV.delete("ATLAS_GUARDRAILS_CONFIG")
    end
    boot&.mcp_host&.close if defined?(boot) && boot.respond_to?(:mcp_host)
    Dir.chdir(prev_dir) if defined?(prev_dir) && prev_dir && Dir.exist?(prev_dir)
  end

  metrics["wall_time_s"] = (Time.now.utc - started).round(3)
  metrics["notes"] = notes if notes
  [metrics, session_id]
end

tasks.each do |task|
  phases = AtlasAgentHarness::SuiteTasks.phases_for(task)
  phase_metrics = []
  phase_evals = []
  session_id = nil
  started = Time.now.utc
  notes = nil
  keep = false
  workdir = nil
  memory_store = nil

  begin
    phases.each do |phase|
      phase_spec = phase["id"] ? phase : nil
      prep = AtlasAgentHarness::SuiteTasks.prepare!(
        run_id: run_id,
        harness: "atlas",
        task: task,
        phase: phase_spec,
        keep_workdir: keep
      )
      workdir = prep[:workdir]
      memory_store ||= AtlasAgentHarness::BenchMemoryStore.new(
        path: File.join(workdir, ".atlas", "bench_memory.json"),
        workdir: workdir
      )
      metrics, sid = run_atlas_phase!(
        task: task,
        prep: prep,
        model: model,
        suite: suite,
        run_id: run_id,
        memory_store: memory_store
      )
      session_id ||= sid
      memory_store.ingest_memory_md! if Dir.exist?(workdir)
      phase_metrics << metrics
      notes ||= metrics.delete("notes")

      eval_task = task.merge(
        "expect" => prep[:expect],
        "judge_rubric" => phase["judge_rubric"] || task["judge_rubric"]
      )
      phase_evals << judge.evaluate(task: eval_task, workdir: workdir, metrics: metrics)

      between = phase["between"] || {}
      if between["wipe"] && Dir.exist?(workdir)
        AtlasAgentHarness::SuiteTasks.between_phases!(workdir: workdir, wipe: between["wipe"])
        memory_store.ingest_memory_md!
      end
      keep = true
    end

    metrics = AtlasAgentHarness::PhaseRunner.aggregate_metrics(phase_metrics)
    evaluation = AtlasAgentHarness::PhaseRunner.merge_evaluation(
      phase_evals,
      phase_metrics: phase_metrics,
      compare_phases: task["compare_phases"]
    )
  rescue StandardError => e
    warn "atlas task aborted #{task['id']}: #{e.class}: #{e.message}"
    notes = [notes, e.message].compact.join("; ")
    metrics = AtlasAgentHarness::PhaseRunner.aggregate_metrics(phase_metrics)
    evaluation = {
      task_success: 0.0,
      checks: [{ kind: "runner_error", ok: false, detail: e.message }],
      artifacts: [],
      judge: nil
    }
    phase_evals << evaluation if phase_evals.empty?
  end

  finished = Time.now.utc
  metrics["wall_time_s"] = (finished - started).round(3)
  metrics["task_success"] = evaluation[:task_success]
  metrics["artifact_quality"] = evaluation.dig(:judge, :score)
  metrics["efficiency"] = AtlasAgentHarness::Scoring.efficiency(metrics)

  payload = {
    suite_id: suite["suite_id"],
    task_id: task["id"],
    harness: "atlas",
    model: model,
    run_id: run_id,
    session_id: session_id,
    started_at: started.iso8601,
    finished_at: finished.iso8601,
    metrics: metrics,
    artifacts: evaluation[:artifacts],
    checks: evaluation[:checks],
    judge: evaluation[:judge],
    notes: notes,
    source: "local",
    depth: task["depth"] || "baseline"
  }

  out_path = File.join(OUT_DIR, "#{run_id}_atlas_#{task['id']}.json")
  File.write(out_path, JSON.pretty_generate(payload))
  puts "wrote #{out_path} success=#{metrics['task_success']} tokens=#{metrics['llm_tokens']} rounds=#{metrics['llm_rounds']}"
end
