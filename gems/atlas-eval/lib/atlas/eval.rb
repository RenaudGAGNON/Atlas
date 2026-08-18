# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"
require "atlas/memory"
require "atlas/mission"

module Atlas
  module Eval
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-eval"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-eval.gemspec"))
loader.push_dir(File.join(__dir__, "eval/application"), namespace: Atlas::Eval)
loader.setup

module Atlas
  module Eval
    class Error < Atlas::Error; end
  end
end
