# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"
require "atlas/ports"
require "atlas/workflow"

module Atlas
  module Team
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-team"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-team.gemspec"))
loader.push_dir(File.join(__dir__, "team/domain"), namespace: Atlas::Team)
loader.push_dir(File.join(__dir__, "team/infrastructure"), namespace: Atlas::Team)
loader.setup

require "dry/schema"

module Atlas
  module Team
    class Error < Atlas::Error; end
  end
end
