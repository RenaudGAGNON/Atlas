# frozen_string_literal: true

require "json"
require "optparse"
require_relative "lib/scoring"
require_relative "lib/paths"

run_id = nil
group_by = "task"
dir = nil

OptionParser.new do |o|
  o.on("--run-id ID") { |v| run_id = v }
  o.on("--by FIELD", "task|source") { |v| group_by = v }
end.parse!

dir = ARGV.shift || AtlasAgentHarness::Paths::RESULTS

files = AtlasAgentHarness::Paths.find_result_files(dir, run_id: run_id)

rows = files.filter_map do |path|
  JSON.parse(File.read(path))
rescue JSON::ParserError
  nil
end

score = ->(m) { AtlasAgentHarness::Scoring.composite(m) }

if group_by == "source"
  puts %w[source harness n mean_success mean_tokens mean_rounds mean_quality].join("\t")
  grouped = rows.group_by { |r| [r["source"] || "local", r["harness"]] }
  grouped.keys.sort.each do |(source, harness)|
    list = grouped[[source, harness]]
    n = list.size
    mean = lambda { |key| (list.sum { |r| r.dig("metrics", key).to_f } / n).round(4) }
    puts [
      source,
      harness,
      n,
      mean.call("task_success"),
      mean.call("llm_tokens").round(1),
      mean.call("llm_rounds").round(2),
      mean.call("artifact_quality")
    ].join("\t")
  end
  exit
end

by_task = Hash.new { |h, k| h[k] = {} }
rows.each do |data|
  key = "#{data['source'] || 'local'}::#{data['task_id']}"
  by_task[key][data["harness"]] = data
end

headers = %w[key atlas_success hermes_success other_success atlas_tokens hermes_tokens winner]
puts headers.join("\t")

by_task.keys.sort.each do |key|
  bucket = by_task[key]
  a = bucket["atlas"]&.dig("metrics") || {}
  h = bucket["hermes"]&.dig("metrics") || {}
  o = bucket["other"]&.dig("metrics") || {}

  present = bucket.keys
  winner =
    if present.size < 2
      "incomplete"
    else
      ranked = present.map { |name| [name, score.call(bucket[name]["metrics"] || {})] }
      best = ranked.max_by { |(_, s)| s }
      second = ranked.reject { |(n, _)| n == best[0] }.map { |(_, s)| s }.max || -Float::INFINITY
      (best[1] - second).abs < 0.25 ? "tie" : best[0]
    end

  puts [
    key,
    a["task_success"],
    h["task_success"],
    o["task_success"],
    a["llm_tokens"],
    h["llm_tokens"],
    winner
  ].join("\t")
end
