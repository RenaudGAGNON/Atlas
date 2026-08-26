# frozen_string_literal: true

# Backfill Hermes llm_tokens / llm_rounds / tool_calls from session logs + ~/.hermes/state.db.
#
#   bundle exec ruby benchmarks/agent_harness/backfill_hermes_metrics.rb --run-id 20260823T162515Z
#   bundle exec ruby benchmarks/agent_harness/backfill_hermes_metrics.rb --run-id 20260823T162515Z --rewrite-report

require "bundler/setup"
require "json"
require "optparse"
require "time"

require_relative "lib/hermes_metrics"
require_relative "lib/scoring"
require_relative "lib/aggregator"
require_relative "lib/coverage"
require_relative "lib/task_catalog"
require_relative "lib/paths"

ROOT = File.expand_path(__dir__)
REPO = File.expand_path("../..", ROOT)
RESULTS = AtlasAgentHarness::Paths::RESULTS

opts = { run_id: nil, rewrite_report: false, dry: false }
OptionParser.new do |o|
  o.on("--run-id ID", String) { |v| opts[:run_id] = v }
  o.on("--rewrite-report") { opts[:rewrite_report] = true }
  o.on("--dry") { opts[:dry] = true }
end.parse!
abort "usage: backfill_hermes_metrics.rb --run-id <id>" if opts[:run_id].to_s.empty?

prefix = opts[:run_id]
files = AtlasAgentHarness::Paths.find_result_files(RESULTS, run_id: prefix).select do |f|
  File.basename(f).include?("_hermes_")
end
abort "no hermes results for #{prefix}" if files.empty?

updated = 0
files.each do |path|
  data = JSON.parse(File.read(path))
  task_id = data["task_id"]
  run_id = data["run_id"]
  next unless data["harness"] == "hermes"

  workdir = File.join(REPO, "tmp/bench", run_id, "hermes", task_id)
  metrics = AtlasAgentHarness::HermesMetrics.extract(workdir: workdir)
  next if metrics["llm_tokens"].to_i.zero? && metrics["llm_rounds"].to_i.zero?

  sid = metrics.delete("session_id")
  data["metrics"] ||= {}
  data["metrics"]["llm_tokens"] = metrics["llm_tokens"].to_i
  data["metrics"]["llm_tokens_in"] = metrics["llm_tokens_in"] if metrics["llm_tokens_in"]
  data["metrics"]["llm_tokens_out"] = metrics["llm_tokens_out"] if metrics["llm_tokens_out"]
  data["metrics"]["llm_tokens_cache"] = metrics["llm_tokens_cache"] if metrics["llm_tokens_cache"]
  data["metrics"]["llm_rounds"] = metrics["llm_rounds"].to_i
  data["metrics"]["tool_calls"] = metrics["tool_calls"].to_i
  data["metrics"]["efficiency"] = AtlasAgentHarness::Scoring.efficiency(data["metrics"])
  data["session_id"] ||= sid
  note = "tokens_backfilled_from_hermes_db"
  data["notes"] = [data["notes"], note].compact.map(&:to_s).reject(&:empty?).uniq.join("; ")

  puts "#{File.basename(path)} tokens=#{metrics['llm_tokens']} rounds=#{metrics['llm_rounds']} tools=#{metrics['tool_calls']}"
  next if opts[:dry]

  File.write(path, JSON.pretty_generate(data))
  updated += 1
end

puts "updated=#{updated}/#{files.size}"

if opts[:rewrite_report] && !opts[:dry]
  results_dir = File.directory?(File.join(RESULTS, prefix)) ? File.join(RESULTS, prefix) : RESULTS
  report_json = AtlasAgentHarness::Paths.report_json_path(results_dir, prefix)
  prev = File.file?(report_json) ? JSON.parse(File.read(report_json)) : {}
  agg = AtlasAgentHarness::Aggregator.new(results_dir: results_dir, protocol_id: prefix)
  data = agg.report(
    coverage: prev["coverage"] || AtlasAgentHarness::Coverage.probe,
    waves_run: prev["waves_run"] || [{ "wave" => "A", "status" => "ok" }],
    model: prev["model"] || agg.rows.dig(0, "model") || "unknown",
    seeds: prev["seeds"] || 1,
    mode: prev["mode"] || "backfill"
  )
  File.write(report_json, JSON.pretty_generate(data))
  md_path = AtlasAgentHarness::Paths.report_md_path(results_dir, prefix)
  File.write(md_path, agg.to_markdown(data))
  puts "rewrote #{md_path} (hermes mean_tokens=#{data['by_source'].find { |r| r['harness'] == 'hermes' && r['source'] == 'local' }&.dig('mean_tokens')})"
end
