# frozen_string_literal: true

require "zeitwerk"
require "yaml"

require "atlas/types"
require "atlas/ports"
require "atlas/response"

# Eager-load Result helpers before application use cases reference ResultMixin.
Atlas::Types.const_get(:Result)

module Atlas
  module Router
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-router"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-router.gemspec"))
loader.push_dir(File.join(__dir__, "router/application"), namespace: Atlas::Router)
loader.push_dir(File.join(__dir__, "router/infrastructure"), namespace: Atlas::Router)
loader.setup

module Atlas
  module Router
    class Error < Atlas::Error; end
  end
end
