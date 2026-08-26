# frozen_string_literal: true

require "zeitwerk"

require "atlas/memory"
require "atlas/context"
require "atlas/types"
require "atlas/ports"
require "atlas/workflow"
require "atlas/mission"
require "atlas/runtime"
require "atlas/tools"
require "atlas/team"
require "atlas/router"
require "atlas/eval"
require "atlas/swarm"
require "atlas/plugins"

require_relative "boot"

module Atlas
  module Supervisor
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-supervisor"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-supervisor.gemspec"))
loader.push_dir(File.join(__dir__, "supervisor/application"), namespace: Atlas::Supervisor)
loader.push_dir(File.join(__dir__, "supervisor/infrastructure"), namespace: Atlas::Supervisor)
loader.setup

module Atlas
  module Supervisor
    class Error < Atlas::Error; end
  end
end
