# frozen_string_literal: true

# τ²-bench adapter — run official CLI and/or import results.json
#
# Install (outside Atlas):
#   git clone https://github.com/sierra-research/tau2-bench && cd tau2-bench && uv sync
#
# Import only:
#   bundle exec ruby benchmarks/agent_harness/adapters/tau2.rb import \
#     --results /path/to/tau2-bench/data/simulations/RUN/results.json \
#     --harness atlas --run-id RID
#
# Exec + import (requires `tau2` on PATH):
#   bundle exec ruby benchmarks/agent_harness/adapters/tau2.rb exec \
#     --domain mock --agent-llm gpt-4.1 --user-llm gpt-4.1 \
#     --num-tasks 2 --harness atlas --run-id RID
#
# Dry fixture:
#   bundle exec ruby benchmarks/agent_harness/adapters/tau2.rb import --fixture --harness atlas

require "fileutils"
require "json"
require "open3"
require "optparse"
require "time"

require_relative "../lib/result_writer"
require_relative "../lib/tau2_import"
require_relative "../lib/paths"

command = ARGV.shift || "import"
opts = {
  harness: ENV.fetch("ATLAS_BENCH_HARNESS", "other"),
  run_id: ENV.fetch("ATLAS_BENCH_RUN_ID", Time.now.utc.strftime("%Y%m%dT%H%M%SZ")),
  out_dir: nil,
  domain: "mock",
  agent_llm: ENV.fetch("ATLAS_BENCH_MODEL", "gpt-4.1"),
  user_llm: ENV.fetch("ATLAS_BENCH_USER_MODEL", "gpt-4.1"),
  num_tasks: 5,
  num_trials: 1,
  tau2_root: ENV["TAU2_ROOT"],
  aggregate: true,
  per_task: false
}

OptionParser.new do |o|
  o.on("--results PATH") { |v| opts[:results] = v }
  o.on("--harness NAME") { |v| opts[:harness] = v }
  o.on("--run-id ID") { |v| opts[:run_id] = v }
  o.on("--out-dir PATH") { |v| opts[:out_dir] = v }
  o.on("--domain NAME") { |v| opts[:domain] = v }
  o.on("--agent-llm NAME") { |v| opts[:agent_llm] = v }
  o.on("--user-llm NAME") { |v| opts[:user_llm] = v }
  o.on("--num-tasks N", Integer) { |v| opts[:num_tasks] = v }
  o.on("--num-trials N", Integer) { |v| opts[:num_trials] = v }
  o.on("--tau2-root PATH") { |v| opts[:tau2_root] = v }
  o.on("--save-to NAME") { |v| opts[:save_to] = v }
  o.on("--per-task") { opts[:per_task] = true }
  o.on("--no-aggregate") { opts[:aggregate] = false }
  o.on("--fixture") { opts[:fixture] = true }
end.parse!(ARGV)

opts[:out_dir] ||= AtlasAgentHarness::Paths.results_dir_for(opts[:run_id])

def which_tau2(root)
  return "tau2" if system("command -v tau2 >/dev/null 2>&1")
  return File.join(root, ".venv/bin/tau2") if root && File.executable?(File.join(root, ".venv/bin/tau2"))
  return "uv run --directory #{root} tau2" if root && File.directory?(root)

  nil
end

def write_rows(rows, out_dir)
  rows.each do |payload|
    path = AtlasAgentHarness::ResultWriter.write(out_dir, payload)
    puts "wrote #{path} success=#{payload[:metrics]['task_success']}"
  end
end

case command
when "import"
  results_path =
    if opts[:fixture]
      File.join(__dir__, "..", "fixtures", "tau2_results.json")
    else
      opts[:results] || abort("missing --results PATH (or --fixture)")
    end
  importer = AtlasAgentHarness::Tau2Import.new(results_path)
  rows = []
  rows << importer.summary_result(run_id: opts[:run_id], harness: opts[:harness], fixture: opts[:fixture]) if opts[:aggregate]
  rows.concat(importer.each_result(run_id: opts[:run_id], harness: opts[:harness], fixture: opts[:fixture])) if opts[:per_task] || !opts[:aggregate]
  write_rows(rows, opts[:out_dir])

when "exec"
  tau2 = which_tau2(opts[:tau2_root])
  abort("tau2 CLI not found — set TAU2_ROOT or install sierra-research/tau2-bench") unless tau2

  save_to = opts[:save_to] || "atlas_#{opts[:run_id]}"
  cmd = [
    *tau2.split(" "),
    "run",
    "--domain", opts[:domain],
    "--agent-llm", opts[:agent_llm],
    "--user-llm", opts[:user_llm],
    "--num-tasks", opts[:num_tasks].to_s,
    "--num-trials", opts[:num_trials].to_s,
    "--save-to", save_to
  ]
  puts "exec: #{cmd.join(' ')}"
  ok = system(*cmd)
  abort("tau2 run failed") unless ok

  root = opts[:tau2_root] || Dir.pwd
  results_path = File.join(root, "data/simulations", save_to, "results.json")
  abort("missing #{results_path}") unless File.file?(results_path)

  importer = AtlasAgentHarness::Tau2Import.new(results_path)
  rows = []
  rows << importer.summary_result(run_id: opts[:run_id], harness: opts[:harness], fixture: false) if opts[:aggregate]
  rows.concat(importer.each_result(run_id: opts[:run_id], harness: opts[:harness], fixture: false)) if opts[:per_task]
  write_rows(rows, opts[:out_dir])

else
  abort("unknown command #{command} (import|exec)")
end
