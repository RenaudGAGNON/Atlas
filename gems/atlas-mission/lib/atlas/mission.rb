# frozen_string_literal: true

require "zeitwerk"
require "securerandom"

require "atlas/types"
require "atlas/ports"
require "atlas/events"
require "atlas/workflow"

module Atlas
  module Mission
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-mission"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-mission.gemspec"))
loader.push_dir(File.join(__dir__, "mission/domain"), namespace: Atlas::Mission)
loader.push_dir(File.join(__dir__, "mission/application"), namespace: Atlas::Mission)
loader.push_dir(File.join(__dir__, "mission/infrastructure"), namespace: Atlas::Mission)
loader.setup

require "dry/schema"
require "sequel"

module Atlas
  module Mission
    class Error < Atlas::Error; end

    class ConflictError < Atlas::Types::BoundaryError; end
  end
end
