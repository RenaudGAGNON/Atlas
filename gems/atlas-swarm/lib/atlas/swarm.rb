# frozen_string_literal: true

require "sequel"
require "zeitwerk"

require "atlas/types"
require "atlas/ports"
require "atlas/mission"

module Atlas
  module Swarm
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-swarm"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-swarm.gemspec"))
loader.push_dir(File.join(__dir__, "swarm/domain"), namespace: Atlas::Swarm)
loader.push_dir(File.join(__dir__, "swarm/application"), namespace: Atlas::Swarm)
loader.push_dir(File.join(__dir__, "swarm/infrastructure"), namespace: Atlas::Swarm)
loader.setup

module Atlas
  module Swarm
    class Error < Atlas::Error
      attr_reader :code

      def initialize(message = nil, code: nil)
        @code = code
        super(message)
      end
    end
  end
end
