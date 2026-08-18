# frozen_string_literal: true

require_relative "lib/atlas/memory/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-memory"
  spec.version = Atlas::Memory::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Structured memory fabric — scopes, FTS recall, optional Qdrant"
  spec.description = "Hexagonal gem for memory retain/recall, L0 projection, and project layout."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
