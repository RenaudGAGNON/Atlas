# frozen_string_literal: true

# Run Hermes on the same suite.yml tasks / inputs as Atlas.

require "bundler/setup"
require "fileutils"
require "json"
require "open3"
require "time"

require_relative "lib/suite_tasks"
require_relative "lib/artifact_judge"
require_relative "lib/coverage"
require_relative "lib/hermes_metrics"
require_relative "lib/scoring"
require_relative "lib/phase_runner"
require_relative "lib/paths"

ROOT = AtlasAgentHarness::SuiteTasks::ROOT

suite = AtlasAgentHarness::SuiteTasks.suite
run_id = ENV.fetch("ATLAS_BENCH_RUN_ID", Time.now.utc.strftime("%Y%m%dT%H%M%SZ"))
OUT_DIR = AtlasAgentHarness::Paths.results_dir_for(run_id)
FileUtils.mkdir_p(OUT_DIR)
model = ENV.fetch("ATLAS_BENCH_MODEL", "openai/gpt-4o")
if ENV["ATLAS_BENCH_DRY"] == "1"
  abort("ATLAS_BENCH_DRY removed — run live with OPENROUTER_API_KEY / OPENAI_API_KEY")
end
task_filters = ENV.fetch("ATLAS_BENCH_TASKS", "").split(",").map(&:strip).reject(&:empty?)
task_filters = AtlasAgentHarness::Coverage::WAVE_A_TASKS if task_filters.empty?

hermes_bin = ENV.fetch("HERMES_BIN", "hermes")
hermes_ok = system("command -v #{hermes_bin} >/dev/null 2>&1")
yolo = hermes_ok && system("#{hermes_bin} chat --help 2>&1 | grep -q -- '--yolo'")

unless hermes_ok
  warn "hermes CLI not found (#{hermes_bin}). Install NousResearch/hermes-agent or set HERMES_BIN."
  exit 2
end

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
tasks = AtlasAgentHarness::SuiteTasks.shared_tasks(ids: task_filters)

def run_hermes_phase!(hermes_bin:, model:, workdir:, prompt_file:, yolo:, toolsets:, max_turns: nil, skills: nil)
  cmd = [
    hermes_bin, "chat",
    "-Q",
    "--ignore-user-config",
    "--ignore-rules",
    "--provider", "openrouter",
    "-m", model,
    "--toolsets", toolsets,
    "--query-file", prompt_file
  ]
  cmd += ["--yolo"] if yolo
  cmd += ["--max-turns", max_turns.to_s] if max_turns&.positive?
  cmd += ["-s", skills] if skills && !skills.empty?

  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  stdout, status = Open3.capture2e(ENV.to_h, *cmd, chdir: workdir)
  wall = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  File.write(File.join(workdir, "hermes.stdout.log"), stdout.to_s)
  extracted = AtlasAgentHarness::HermesMetrics.extract(workdir: workdir, stdout: stdout.to_s)
  session_id = extracted.delete("session_id")
  if session_id
    File.open(File.join(workdir, "hermes_sessions.jsonl"), "a") do |f|
      f.puts({ session_id: session_id, at: Time.now.utc.iso8601 }.to_json)
    end
  end
  {
    ok: status.success?,
    wall_time_s: wall.round(3),
    status: status.exitstatus,
    metrics: extracted,
    session_id: session_id
  }
end

tasks.each do |task|
  phases = AtlasAgentHarness::SuiteTasks.phases_for(task)
  phase_metrics = []
  phase_evals = []
  started = Time.now.utc
  notes = nil
  keep = false
  workdir = nil
  toolsets = AtlasAgentHarness::PhaseRunner.hermes_toolsets_for(task)
  skills = AtlasAgentHarness::PhaseRunner.hermes_skills_flag(task)
  session_ids = []

  begin
    phases.each do |phase|
      phase_spec = phase["id"] ? phase : nil
      prep = AtlasAgentHarness::SuiteTasks.prepare!(
        run_id: run_id,
        harness: "hermes",
        task: task,
        phase: phase_spec,
        keep_workdir: keep
      )
      workdir = prep[:workdir]
      metrics = {
        "llm_tokens" => 0,
        "llm_rounds" => 0,
        "wall_time_s" => 0.0,
        "tool_calls" => 0
      }
      max_turns = AtlasAgentHarness::PhaseRunner.hermes_max_turns(task, phase_expect: prep[:expect])

      begin
        result = run_hermes_phase!(
          hermes_bin: hermes_bin,
          model: model,
          workdir: workdir,
          prompt_file: prep[:prompt_file],
          yolo: yolo,
          toolsets: toolsets,
          max_turns: max_turns,
          skills: skills
        )
        metrics["wall_time_s"] = result[:wall_time_s]
        metrics.merge!(result[:metrics])
        session_ids << result[:session_id] if result[:session_id]
        notes = "hermes_exit=#{result[:status]}" unless result[:ok]
      rescue StandardError => e
        warn "hermes run failed for #{task['id']}/#{prep[:phase_id]}: #{e.class}: #{e.message}"
        notes = e.message
      end

      phase_metrics << metrics
      eval_task = task.merge(
        "expect" => prep[:expect],
        "judge_rubric" => phase["judge_rubric"] || task["judge_rubric"]
      )
      phase_evals << judge.evaluate(task: eval_task, workdir: workdir, metrics: metrics)

      between = phase["between"] || {}
      if between["wipe"] && Dir.exist?(workdir)
        AtlasAgentHarness::SuiteTasks.between_phases!(workdir: workdir, wipe: between["wipe"])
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
    warn "hermes task aborted #{task['id']}: #{e.class}: #{e.message}"
    notes = [notes, e.message].compact.join("; ")
    metrics = AtlasAgentHarness::PhaseRunner.aggregate_metrics(phase_metrics)
    evaluation = {
      task_success: 0.0,
      checks: [{ kind: "runner_error", ok: false, detail: e.message }],
      artifacts: [],
      judge: nil
    }
  end

  finished = Time.now.utc
  metrics["wall_time_s"] = (finished - started).round(3) if metrics["wall_time_s"].to_f.zero?
  metrics["task_success"] = evaluation[:task_success]
  metrics["artifact_quality"] = evaluation.dig(:judge, :score)
  metrics["efficiency"] = AtlasAgentHarness::Scoring.efficiency(metrics)

  payload = {
    suite_id: suite["suite_id"],
    task_id: task["id"],
    harness: "hermes",
    model: model,
    run_id: run_id,
    session_id: session_ids.last,
    hermes_session_ids: session_ids.uniq,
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

  out_path = File.join(OUT_DIR, "#{run_id}_hermes_#{task['id']}.json")
  File.write(out_path, JSON.pretty_generate(payload))
  puts "wrote #{out_path} success=#{metrics['task_success']} wall=#{metrics['wall_time_s']} tokens=#{metrics['llm_tokens']} rounds=#{metrics['llm_rounds']}"
end
