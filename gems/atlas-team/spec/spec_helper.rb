# frozen_string_literal: true

require "bundler/setup"
require "atlas/types"
require "atlas/ports"
require "atlas/workflow"
require "atlas/team"

Dir.glob(File.expand_path("../atlas-mission/spec/support/**/*.rb", __dir__)).each { |f| require f }

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end
  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end
end
