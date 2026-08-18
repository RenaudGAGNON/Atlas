# frozen_string_literal: true

require "bundler/setup"
require "atlas/types"
require "atlas/ports"
require "atlas/response"
require "atlas/tools"
require "atlas/workflow"
require "atlas/mission"
require "atlas/runtime"
require "atlas/team"
require "atlas/router"
require "atlas/eval"
require "atlas/supervisor"

require "fileutils"
require "tmpdir"

Dir.glob(File.expand_path("../atlas-mission/spec/support/**/*.rb", __dir__)).each { |f| require f }

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end
  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end

  config.around do |example|
    Dir.mktmpdir("atlas-home") do |dir|
      previous = ENV["ATLAS_HOME"]
      ENV["ATLAS_HOME"] = dir
      example.run
    ensure
      if previous
        ENV["ATLAS_HOME"] = previous
      else
        ENV.delete("ATLAS_HOME")
      end
    end
  end
end
