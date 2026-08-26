#!/usr/bin/env ruby
# frozen_string_literal: true

# session_end hook — writes .atlas/reflections/{role}/{session_id}.md
require "json"
require "bundler/setup"

payload = JSON.parse($stdin.read)
session_id = payload["session_id"] || payload["sessionId"]
role = payload["role"] || "agent"
if session_id.to_s.empty?
  puts '{"decision":"allow"}'
  exit 0
end

begin
  require "atlas/supervisor"
  require "atlas/cli/infrastructure/database"

  db = Atlas::CLI::Database.connect(profile: ENV.fetch("ATLAS_PROFILE", "default"))
  event_store = Atlas::Runtime::SequelEventStore.new(db) if db.table_exists?(:runtime_events)
  eval_report = Atlas::Supervisor::SessionEvalLoader.load(session_id: session_id)

  memory_store = Atlas::Supervisor::MemoryContextWiring.memory_store(db)
  pipeline = Atlas::Memory::FailureMemoryPipeline.new(db: db, memory_store: memory_store)

  Atlas::Supervisor::SessionReflection.new(
    event_store: event_store,
    failure_pipeline: pipeline
  ).call(session_id: session_id, role: role, eval_report: eval_report)
rescue StandardError
  # Never block session end on reflection errors
end

puts '{"decision":"allow"}'
