# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"

module Atlas
  module Context
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-context"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-context.gemspec"))
loader.push_dir(File.join(__dir__, "context/domain"), namespace: Atlas::Context)
loader.push_dir(File.join(__dir__, "context/application"), namespace: Atlas::Context)
loader.push_dir(File.join(__dir__, "context/infrastructure"), namespace: Atlas::Context)
loader.setup

module Atlas
  module Context
    class Error < Atlas::Error; end
  end
end
