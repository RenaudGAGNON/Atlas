# frozen_string_literal: true

require_relative "lib/atlas/supervisor/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-supervisor"
  spec.version = Atlas::Supervisor::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Team supervisor — workflow and mission orchestration"
  spec.description = "Orchestrates workflow runs and BMAD missions with role-based tool filtering and fiber dispatch."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-context", "~> 0.1"
  spec.add_dependency "atlas-eval", "~> 0.1"
  spec.add_dependency "atlas-memory", "~> 0.1"
  spec.add_dependency "atlas-mcp", "~> 0.1"
  spec.add_dependency "atlas-mission", "~> 0.1"
  spec.add_dependency "atlas-plugins", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-router", "~> 0.1"
  spec.add_dependency "atlas-runtime", "~> 0.1"
  spec.add_dependency "atlas-swarm", "~> 0.1"
  spec.add_dependency "atlas-team", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "atlas-workflow", "~> 0.1"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
