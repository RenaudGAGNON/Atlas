# frozen_string_literal: true

require_relative "lib/atlas/eval/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-eval"
  spec.version = Atlas::Eval::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Post-mission heuristic evaluation"
  spec.description = "Scores missions on five axes and emits failure memory candidates."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-memory", "~> 0.1"
  spec.add_dependency "atlas-mission", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
