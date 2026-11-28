# frozen_string_literal: true

require_relative "lib/atlas/tools/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-tools"
  spec.version = Atlas::Tools::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Declarative tool DSL and registry for Atlas"
  spec.description = "Tool definitions with dry-schema, capabilities, and workflow handlers."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-router", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "dry-schema", "~> 1.14"
  spec.metadata["rubygems_mfa_required"] = "true"
end
