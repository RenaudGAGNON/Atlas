# frozen_string_literal: true

require "benchmark"

# Bench 50 concurrent RunTurn streams (MockProvider with delta sleep).
# Usage: RUBY_YJIT_ENABLE=1 bundle exec ruby benchmarks/fiber_stream_bench.rb

require "bundler/setup"
require "atlas/runtime"
require "atlas/tools"

COUNT = (ENV.fetch("ATLAS_FIBER_BENCH_COUNT", "50")).to_i
DELTA_SLEEP = (ENV.fetch("ATLAS_FIBER_BENCH_DELTA_SLEEP", "0.002")).to_f

provider = Atlas::Runtime::MockProvider.new(delta_sleep: DELTA_SLEEP)
registry = Atlas::Tools::Boot.default_registry
run_turn = Atlas::Runtime::RunTurn.new(llm_provider: provider, tool_registry: registry)

elapsed = Benchmark.realtime do
  if Atlas::Runtime::Reactor.async_available?
    Atlas::Runtime::Reactor.run do
      tasks = Array.new(COUNT) do |i|
        Async do
          run_turn.call(session_id: "bench-#{i}", user_message: "ping #{i}", system_role: "developer")
        end
      end
      tasks.each(&:wait)
    end
  else
    COUNT.times do |i|
      run_turn.call(session_id: "bench-#{i}", user_message: "ping #{i}", system_role: "developer")
    end
  end
end

puts "fiber_stream_bench count=#{COUNT} elapsed=#{elapsed.round(3)}s avg=#{(elapsed / COUNT).round(4)}s"

if ENV["ATLAS_STRICT_FIBER_BENCH"] == "1" && elapsed > 30
  warn "FAIL: elapsed #{elapsed}s exceeds 30s threshold"
  exit 1
end
