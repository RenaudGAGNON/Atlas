# frozen_string_literal: true

# Unified runner: local Atlas suite + τ²-bench + SWE-bench
#
# Usage:
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite local
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite tau2 --fixture
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite swebench --fixture
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite all --fixture --compare
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite all --compare
#
# Live external:
#   TAU2_ROOT=~/src/tau2-bench bundle exec ruby benchmarks/agent_harness/run.rb \
#     --suite tau2 --exec --domain mock --num-tasks 2 --harness atlas
#   bundle exec ruby benchmarks/agent_harness/run.rb --suite swebench --eval \
#     --predictions /tmp/preds.jsonl --harness atlas

require "optparse"
require "time"

ROOT = __dir__
opts = {
  suite: "local",
  fixture: false,
  exec: false,
  eval: false,
  compare: false,
  harness: ENV.fetch("ATLAS_BENCH_HARNESS", "atlas"),
  run_id: ENV.fetch("ATLAS_BENCH_RUN_ID", Time.now.utc.strftime("%Y%m%dT%H%M%SZ")),
  model: ENV.fetch("ATLAS_BENCH_MODEL", "openrouter/auto"),
  domain: "mock",
  num_tasks: 5,
  dataset: "lite",
  predictions: nil,
  tau2_results: nil,
  swe_report: nil,
  tau2_root: ENV["TAU2_ROOT"]
}

OptionParser.new do |o|
  o.banner = "Usage: run.rb [options]"
  o.on("--suite NAME", "local|tau2|swebench|all") { |v| opts[:suite] = v }
  o.on("--dry", "REMOVED — live agent runs only") do
    abort("--dry removed: use live runs (OPENROUTER_API_KEY) or --fixture for external imports only")
  end
  o.on("--fixture") { opts[:fixture] = true }
  o.on("--exec") { opts[:exec] = true }
  o.on("--eval") { opts[:eval] = true }
  o.on("--compare") { opts[:compare] = true }
  o.on("--harness NAME") { |v| opts[:harness] = v }
  o.on("--run-id ID") { |v| opts[:run_id] = v }
  o.on("--model NAME") { |v| opts[:model] = v }
  o.on("--domain NAME") { |v| opts[:domain] = v }
  o.on("--num-tasks N", Integer) { |v| opts[:num_tasks] = v }
  o.on("--dataset NAME") { |v| opts[:dataset] = v }
  o.on("--predictions PATH") { |v| opts[:predictions] = v }
  o.on("--tau2-results PATH") { |v| opts[:tau2_results] = v }
  o.on("--swe-report PATH") { |v| opts[:swe_report] = v }
  o.on("--tau2-root PATH") { |v| opts[:tau2_root] = v }
end.parse!

def sh!(*parts)
  cmd = parts.flatten.compact.map(&:to_s)
  puts "+ #{cmd.join(' ')}"
  system({ "ATLAS_BENCH_RUN_ID" => ENV["ATLAS_BENCH_RUN_ID"] }.merge(ENV), *cmd) || abort("failed: #{cmd.join(' ')}")
end

ENV["ATLAS_BENCH_RUN_ID"] = opts[:run_id]
ENV["ATLAS_BENCH_MODEL"] = opts[:model]
ENV["ATLAS_BENCH_HARNESS"] = opts[:harness]
ENV.delete("ATLAS_BENCH_DRY")
ENV["TAU2_ROOT"] = opts[:tau2_root] if opts[:tau2_root]

suites = opts[:suite] == "all" ? %w[local tau2 swebench] : [opts[:suite]]

suites.each do |suite|
  case suite
  when "local"
    sh!("bundle", "exec", "ruby", File.join(ROOT, "run_atlas.rb"))
  when "tau2"
    if opts[:exec]
      sh!(
        "bundle", "exec", "ruby", File.join(ROOT, "adapters/tau2.rb"), "exec",
        "--domain", opts[:domain],
        "--agent-llm", opts[:model],
        "--user-llm", ENV.fetch("ATLAS_BENCH_USER_MODEL", opts[:model]),
        "--num-tasks", opts[:num_tasks].to_s,
        "--harness", opts[:harness],
        "--run-id", opts[:run_id],
        opts[:tau2_root] ? ["--tau2-root", opts[:tau2_root]] : nil
      )
    else
      args = [
        "bundle", "exec", "ruby", File.join(ROOT, "adapters/tau2.rb"), "import",
        "--harness", opts[:harness],
        "--run-id", opts[:run_id]
      ]
      args += opts[:fixture] ? ["--fixture"] : ["--results", opts[:tau2_results] || abort("--tau2-results or --fixture required")]
      sh!(*args)
    end
  when "swebench"
    if opts[:eval]
      preds = opts[:predictions] || abort("--predictions required for --eval")
      sh!(
        "bundle", "exec", "ruby", File.join(ROOT, "adapters/swebench.rb"), "eval",
        "--predictions", preds,
        "--dataset", opts[:dataset],
        "--harness", opts[:harness],
        "--run-id", opts[:run_id]
      )
    else
      args = [
        "bundle", "exec", "ruby", File.join(ROOT, "adapters/swebench.rb"), "import",
        "--harness", opts[:harness],
        "--run-id", opts[:run_id]
      ]
      if opts[:fixture]
        args << "--fixture"
      else
        args += ["--report", opts[:swe_report] || abort("--swe-report or --fixture required")]
        args += ["--predictions", opts[:predictions]] if opts[:predictions]
      end
      sh!(*args)
    end
  else
    abort("unknown suite #{suite}")
  end
end

if opts[:compare]
  sh!("bundle", "exec", "ruby", File.join(ROOT, "compare.rb"), File.join(ROOT, "results"), "--run-id", opts[:run_id])
end

puts "done suite=#{suites.join(',')} run_id=#{opts[:run_id]}"
