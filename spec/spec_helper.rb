# frozen_string_literal: true

require "bundler/setup"

# Foundation gems only — avoid loading root atlas meta-gem in unit tests.
require "atlas/memory"
require "atlas/context"
require "atlas/types"
require "atlas/ports"
require "atlas/events"
require "atlas/response"
require "atlas/tools"
require "atlas/workflow"
require "atlas/mission"
require "atlas/team"
require "atlas/supervisor"
require "atlas/swarm"
require "atlas/runtime"
require "atlas/validator"
require "atlas/router"
require "atlas/eval"
require "atlas/plugins"
require "atlas/mcp"
require "atlas/admin"
require "atlas/cli"
require "atlas/gateway"

Dir.glob(File.expand_path("../gems/atlas-mission/spec/support/**/*.rb", __dir__)).each { |f| require f }

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.filter_run_when_matching :focus
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.after do
    Atlas::Plugin.reset! if defined?(Atlas::Plugin)
  end
end
