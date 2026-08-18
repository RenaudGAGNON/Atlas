# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"
require "atlas/tools"
require "atlas/response"

module Atlas
  module Validator
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-validator"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-validator.gemspec"))
loader.push_dir(File.join(__dir__, "validator/application"), namespace: Atlas::Validator)
loader.push_dir(File.join(__dir__, "validator/infrastructure"), namespace: Atlas::Validator)
loader.setup

module Atlas
  module Validator
    class Error < Atlas::Error; end
  end
end
