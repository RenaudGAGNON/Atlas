# frozen_string_literal: true

namespace :bench do
  desc "Run fiber stream benchmark (50 concurrent RunTurn by default)"
  task fibers: :environment do
    load Rails.root.join("benchmarks/fiber_stream_bench.rb") if defined?(Rails)
    system({ "RUBY_YJIT_ENABLE" => "1" }, "bundle exec ruby benchmarks/fiber_stream_bench.rb") || exit(1)
  end
end

task :environment do
  # no-op for standalone monorepo
end
