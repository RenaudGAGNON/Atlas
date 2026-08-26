# frozen_string_literal: true

# Atlas vs Hermes — same suite, both agents, comparative report (live only).
#
#   export OPENROUTER_API_KEY=...
#   # hermes on PATH (https://github.com/NousResearch/hermes-agent)
#   bundle exec ruby benchmarks/agent_harness/protocol.rb --model openai/gpt-4o
#
# Output: results/<id>/<id>_report.md

require "optparse"
require_relative "lib/protocol_runner"

opts = {
  model: ENV.fetch("ATLAS_BENCH_MODEL", "openai/gpt-4o")
}

OptionParser.new do |o|
  o.banner = "Usage: protocol.rb [--model NAME]"
  o.on("--model NAME", "Pinned agent LLM (default: openai/gpt-4o)") { |v| opts[:model] = v }
  o.on("--dry", "REMOVED — live LLM required") do
    abort("--dry removed: protocol always runs live (set OPENROUTER_API_KEY / OPENAI_API_KEY)")
  end
end.parse!

result = AtlasAgentHarness::ProtocolRunner.new(model: opts[:model]).call
report = result[:report]
puts "winner=#{report['protocol_winner']} n=#{report['n_results']}"
puts "report #{result[:md_path]}"
exit 1 if report["waves_run"].any? { |w| w["status"] == "fail" }
