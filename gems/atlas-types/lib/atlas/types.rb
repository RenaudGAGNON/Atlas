# frozen_string_literal: true

require "zeitwerk"

require_relative "error"

module Atlas
  module Types
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-types"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-types.gemspec"))
loader.push_dir(File.join(__dir__, "types/domain"), namespace: Atlas::Types)
loader.ignore(File.join(__dir__, "types/application"))
loader.ignore(File.join(__dir__, "types/infrastructure"))
loader.setup

require "dry/monads"
require "dry/types"

module Atlas
  module Types
    Types = Dry.Types()
  end
end
