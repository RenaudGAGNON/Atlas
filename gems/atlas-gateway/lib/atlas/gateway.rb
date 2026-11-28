# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"
require "atlas/ports"
require "atlas/response"
require "atlas/runtime"
require "atlas/tools"
require "atlas/context"
require "atlas/supervisor"
require "atlas/team"

module Atlas
  module Gateway
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-gateway"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-gateway.gemspec"))
loader.push_dir(File.join(__dir__, "gateway/domain"), namespace: Atlas::Gateway)
loader.push_dir(File.join(__dir__, "gateway/application"), namespace: Atlas::Gateway)
loader.push_dir(File.join(__dir__, "gateway/infrastructure"), namespace: Atlas::Gateway)
loader.setup

module Atlas
  module Gateway
    class Error < Atlas::Error; end
  end
end
