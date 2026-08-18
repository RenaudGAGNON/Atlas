# frozen_string_literal: true

require_relative "lib/atlas/mission/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-mission"
  spec.version = Atlas::Mission::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Mission persistence — WorkflowRun, Blackboard, Checkpoints"
  spec.description = "Hexagonal gem for mission lifecycle, step runs, blackboard, and crash recovery."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-events", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "atlas-workflow", "~> 0.1"
  spec.add_dependency "dry-schema", "~> 1.14"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
