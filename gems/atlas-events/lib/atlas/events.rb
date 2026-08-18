# frozen_string_literal: true

require "json"
require "time"
require "zeitwerk"

module Atlas
  module Events
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-events"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-events.gemspec"))
loader.push_dir(File.join(__dir__, "events/domain"), namespace: Atlas::Events)
loader.ignore(File.join(__dir__, "events/application"))
loader.ignore(File.join(__dir__, "events/infrastructure"))
loader.setup

require "dry/types"
require "dry/struct"

module Atlas
  module Events
    Types = Dry.Types(default: :strict)
  end
end
