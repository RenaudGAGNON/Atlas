# frozen_string_literal: true

require "zeitwerk"

module Atlas
  module Ports
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-ports"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-ports.gemspec"))
loader.push_dir(File.join(__dir__, "ports/domain"), namespace: Atlas::Ports)
loader.ignore(File.join(__dir__, "ports/application"))
loader.ignore(File.join(__dir__, "ports/infrastructure"))
loader.setup
