# frozen_string_literal: true

require_relative "lib/atlas/cli/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-cli"
  spec.version = Atlas::CLI::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Atlas command-line interface"
  spec.description = "Chat REPL, mission commands, workflow runner, and doctor checks."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-admin", "~> 0.1"
  spec.add_dependency "atlas-context", "~> 0.1"
  spec.add_dependency "atlas-eval", "~> 0.1"
  spec.add_dependency "atlas-gateway", "~> 0.1"
  spec.add_dependency "atlas-memory", "~> 0.1"
  spec.add_dependency "atlas-mcp", "~> 0.1"
  spec.add_dependency "atlas-mission", "~> 0.1"
  spec.add_dependency "atlas-plugin-caveman", "~> 0.1"
  spec.add_dependency "atlas-plugin-codegraph", "~> 0.1"
  spec.add_dependency "atlas-plugin-hermes-fc", "~> 0.1"
  spec.add_dependency "atlas-plugins", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-router", "~> 0.1"
  spec.add_dependency "atlas-runtime", "~> 0.1"
  spec.add_dependency "atlas-supervisor", "~> 0.1"
  spec.add_dependency "atlas-swarm", "~> 0.1"
  spec.add_dependency "atlas-team", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "atlas-validator", "~> 0.1"
  spec.add_dependency "atlas-workflow", "~> 0.1"
  spec.add_dependency "pg", "~> 1.5"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "sqlite3", "~> 2.5"
  spec.add_dependency "thor", "~> 1.3"
  spec.add_dependency "yaml", "~> 0.4"
  spec.metadata["rubygems_mfa_required"] = "true"
end
