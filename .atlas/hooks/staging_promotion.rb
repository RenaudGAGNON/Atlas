#!/usr/bin/env ruby
# frozen_string_literal: true

# post_tool_use — stage tools/plugins written via write_file, create improvement proposal.
require "json"
require "bundler/setup"

payload = JSON.parse($stdin.read)
tool = payload["tool"].to_s
params = payload["params"] || {}
path = params["path"].to_s
unless tool == "write_file" && !path.empty?
  puts '{"decision":"allow"}'
  exit 0
end

begin
  require "atlas/supervisor"
  require "atlas/cli/infrastructure/database"

  db = Atlas::CLI::Database.connect(profile: ENV.fetch("ATLAS_PROFILE", "default"))
  bridge = nil
  bench_path = File.expand_path("../../../benchmarks/agent_harness/lib/improvement_bridge.rb", __dir__)
  if File.file?(bench_path)
    require bench_path
    bridge = AtlasAgentHarness::ImprovementBridge.new
  end

  service = Atlas::Supervisor::StagingPromotionService.new(
    config_root: Dir.pwd,
    db: db,
    improvement_bridge: bridge
  )
  service.ingest_write!(path: path)
rescue Atlas::Types::ValidationError
  # Not a staging path — ignore
rescue StandardError
  # Never block tool execution on staging errors
end

puts '{"decision":"allow"}'
