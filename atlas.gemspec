# frozen_string_literal: true

require_relative "lib/atlas/version"

Gem::Specification.new do |spec|
  spec.name = "atlas"
  spec.version = Atlas::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Atlas Agent OS — deterministic orchestration over a minimal agent runtime"
  spec.description = spec.summary
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,exe,bin}/**/*").select { |f| File.file?(f) }
  end
  spec.bindir = "exe"
  spec.executables = ["atlas"]
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-admin", Atlas::VERSION
  spec.add_dependency "atlas-cli", Atlas::VERSION
  spec.add_dependency "atlas-context", Atlas::VERSION
  spec.add_dependency "atlas-eval", Atlas::VERSION
  spec.add_dependency "atlas-events", Atlas::VERSION
  spec.add_dependency "atlas-gateway", Atlas::VERSION
  spec.add_dependency "atlas-memory", Atlas::VERSION
  spec.add_dependency "atlas-mcp", Atlas::VERSION
  spec.add_dependency "atlas-mission", Atlas::VERSION
  spec.add_dependency "atlas-plugin-caveman", Atlas::VERSION
  spec.add_dependency "atlas-plugin-codegraph", Atlas::VERSION
  spec.add_dependency "atlas-plugin-hermes-fc", Atlas::VERSION
  spec.add_dependency "atlas-plugins", Atlas::VERSION
  spec.add_dependency "atlas-ports", Atlas::VERSION
  spec.add_dependency "atlas-response", Atlas::VERSION
  spec.add_dependency "atlas-router", Atlas::VERSION
  spec.add_dependency "atlas-runtime", Atlas::VERSION
  spec.add_dependency "atlas-supervisor", Atlas::VERSION
  spec.add_dependency "atlas-swarm", Atlas::VERSION
  spec.add_dependency "atlas-team", Atlas::VERSION
  spec.add_dependency "atlas-tools", Atlas::VERSION
  spec.add_dependency "atlas-types", Atlas::VERSION
  spec.add_dependency "atlas-validator", Atlas::VERSION
  spec.add_dependency "atlas-workflow", Atlas::VERSION
  spec.metadata["rubygems_mfa_required"] = "true"
end
