# frozen_string_literal: true

# SWE-bench adapter — import official report / optionally run `swebench eval`
#
# Install (outside Atlas):
#   git clone https://github.com/SWE-bench/SWE-bench && cd SWE-bench && pip install -e .
#
# Import report:
#   bundle exec ruby benchmarks/agent_harness/adapters/swebench.rb import \
#     --report /path/to/report.json --predictions preds.jsonl \
#     --harness atlas --run-id RID
#
# Eval predictions then import:
#   bundle exec ruby benchmarks/agent_harness/adapters/swebench.rb eval \
#     --predictions preds.jsonl --dataset lite --harness atlas --run-id RID
#
# Dry fixture:
#   bundle exec ruby benchmarks/agent_harness/adapters/swebench.rb import --fixture --harness atlas

require "fileutils"
require "json"
require "optparse"
require "time"

require_relative "../lib/result_writer"
require_relative "../lib/swebench_import"
require_relative "../lib/paths"

command = ARGV.shift || "import"
opts = {
  harness: ENV.fetch("ATLAS_BENCH_HARNESS", "other"),
  run_id: ENV.fetch("ATLAS_BENCH_RUN_ID", Time.now.utc.strftime("%Y%m%dT%H%M%SZ")),
  out_dir: nil,
  dataset: "lite",
  workers: 2,
  aggregate: true,
  per_task: false
}

OptionParser.new do |o|
  o.on("--report PATH") { |v| opts[:report] = v }
  o.on("--predictions PATH") { |v| opts[:predictions] = v }
  o.on("--harness NAME") { |v| opts[:harness] = v }
  o.on("--run-id ID") { |v| opts[:run_id] = v }
  o.on("--out-dir PATH") { |v| opts[:out_dir] = v }
  o.on("--dataset NAME") { |v| opts[:dataset] = v }
  o.on("--workers N", Integer) { |v| opts[:workers] = v }
  o.on("--per-task") { opts[:per_task] = true }
  o.on("--no-aggregate") { opts[:aggregate] = false }
  o.on("--fixture") { opts[:fixture] = true }
  o.on("--report-glob GLOB") { |v| opts[:report_glob] = v }
end.parse!(ARGV)

opts[:out_dir] ||= AtlasAgentHarness::Paths.results_dir_for(opts[:run_id])

def write_rows(rows, out_dir)
  rows.each do |payload|
    path = AtlasAgentHarness::ResultWriter.write(out_dir, payload)
    puts "wrote #{path} success=#{payload[:metrics]['task_success']}"
  end
end

def import_report!(opts)
  report =
    if opts[:fixture]
      File.join(__dir__, "..", "fixtures", "swebench_report.json")
    else
      opts[:report] || abort("missing --report PATH (or --fixture)")
    end
  predictions =
    if opts[:fixture]
      File.join(__dir__, "..", "fixtures", "swebench_predictions.jsonl")
    else
      opts[:predictions]
    end

  importer = AtlasAgentHarness::SwebenchImport.new(report_path: report, predictions_path: predictions)
  rows = []
  rows << importer.summary_result(run_id: opts[:run_id], harness: opts[:harness], fixture: opts[:fixture]) if opts[:aggregate]
  rows.concat(importer.each_result(run_id: opts[:run_id], harness: opts[:harness], fixture: opts[:fixture])) if opts[:per_task] || !opts[:aggregate]
  write_rows(rows, opts[:out_dir])
end

case command
when "import"
  import_report!(opts)

when "eval"
  preds = opts[:predictions] || abort("missing --predictions PATH")
  abort("swebench CLI not found") unless system("command -v swebench >/dev/null 2>&1")

  eval_id = "atlas_#{opts[:run_id]}"
  cmd = [
    "swebench", "eval", opts[:dataset],
    "-p", preds,
    "--run-id", eval_id,
    "-j", opts[:workers].to_s
  ]
  puts "exec: #{cmd.join(' ')}"
  ok = system(*cmd)
  abort("swebench eval failed") unless ok

  glob = opts[:report_glob] || "**/#{eval_id}*.json"
  candidates = Dir.glob(glob)
  candidates = Dir.glob("logs/**/*#{eval_id}*.json") if candidates.empty?
  report = candidates.max_by { |p| File.mtime(p) }
  abort("could not locate SWE-bench report for run-id=#{eval_id}") unless report

  opts[:report] = report
  import_report!(opts)

else
  abort("unknown command #{command} (import|eval)")
end
