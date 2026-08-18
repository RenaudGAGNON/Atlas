# frozen_string_literal: true

require "zeitwerk"
require "securerandom"

require "atlas/types"
require "atlas/ports"

module Atlas
  module Workflow
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-workflow"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-workflow.gemspec"))
loader.push_dir(File.join(__dir__, "workflow/domain"), namespace: Atlas::Workflow)
loader.push_dir(File.join(__dir__, "workflow/application"), namespace: Atlas::Workflow)
loader.push_dir(File.join(__dir__, "workflow/infrastructure"), namespace: Atlas::Workflow)
loader.setup

require "dry/schema"

module Atlas
  module Workflow
    class Error < Atlas::Error; end
  end
end
