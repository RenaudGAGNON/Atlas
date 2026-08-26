# frozen_string_literal: true

# Score artifacts in an existing workdir (Atlas or Hermes) and write result JSON.
#
# Usage:
#   ATLAS_BENCH_JUDGE=1 bundle exec ruby benchmarks/agent_harness/judge_only.rb \
#     --task fs_readme_scaffold --workdir tmp/bench/RID/fs_readme_scaffold \
#     --harness hermes --model openrouter/auto --run-id RID

require "bundler/setup"
require "fileutils"
require "json"
require "optparse"
require "time"
require "yaml"
require_relative "lib/artifact_judge"
require_relative "lib/paths"

opts = {
  harness: "hermes",
  model: ENV.fetch("ATLAS_BENCH_MODEL", "openrouter/auto"),
  run_id: Time.now.utc.strftime("%Y%m%dT%H%M%SZ"),
  out_dir: nil
}

OptionParser.new do |o|
  o.on("--task ID") { |v| opts[:task_id] = v }
  o.on("--workdir PATH") { |v| opts[:workdir] = v }
  o.on("--harness NAME") { |v| opts[:harness] = v }
  o.on("--model NAME") { |v| opts[:model] = v }
  o.on("--run-id ID") { |v| opts[:run_id] = v }
  o.on("--out-dir PATH") { |v| opts[:out_dir] = v }
  o.on("--tokens N") { |v| opts[:tokens] = v.to_i }
  o.on("--rounds N") { |v| opts[:rounds] = v.to_i }
  o.on("--tools N") { |v| opts[:tools] = v.to_i }
  o.on("--wall N") { |v| opts[:wall] = v.to_f }
end.parse!

opts[:out_dir] ||= AtlasAgentHarness::Paths.results_dir_for(opts[:run_id])

abort "missing --task / --workdir" unless opts[:task_id] && opts[:workdir]

suite = YAML.load_file(File.join(__dir__, "suite.yml"))
task = suite.fetch("tasks").find { |t| t["id"] == opts[:task_id] }
abort "unknown task" unless task

chat = nil
if ENV["ATLAS_BENCH_JUDGE"] == "1"
  require "atlas/runtime"
  judge_model = suite["judge_model"] || opts[:model]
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
evaluation = judge.evaluate(task: task, workdir: opts[:workdir])
now = Time.now.utc

payload = {
  suite_id: suite["suite_id"],
  task_id: task["id"],
  harness: opts[:harness],
  model: opts[:model],
  run_id: opts[:run_id],
  session_id: nil,
  started_at: now.iso8601,
  finished_at: now.iso8601,
  metrics: {
    task_success: evaluation[:task_success],
    llm_tokens: opts[:tokens] || 0,
    llm_rounds: opts[:rounds] || 0,
    wall_time_s: opts[:wall] || 0.0,
    tool_calls: opts[:tools] || 0,
    artifact_quality: evaluation.dig(:judge, :score)
  },
  artifacts: evaluation[:artifacts],
  checks: evaluation[:checks],
  judge: evaluation[:judge]
}

FileUtils.mkdir_p(opts[:out_dir])
out = File.join(opts[:out_dir], "#{opts[:run_id]}_#{opts[:harness]}_#{task['id']}.json")
File.write(out, JSON.pretty_generate(payload))
puts "wrote #{out}"
