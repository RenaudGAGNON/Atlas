# frozen_string_literal: true

require "zeitwerk"
require "securerandom"

require "atlas/types"
require "atlas/ports"

module Atlas
  module Memory
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-memory"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-memory.gemspec"))
loader.push_dir(File.join(__dir__, "memory/domain"), namespace: Atlas::Memory)
loader.push_dir(File.join(__dir__, "memory/application"), namespace: Atlas::Memory)
loader.push_dir(File.join(__dir__, "memory/infrastructure"), namespace: Atlas::Memory)
loader.setup

require "sequel"

module Atlas
  module Memory
    class Error < Atlas::Error; end
  end
end
