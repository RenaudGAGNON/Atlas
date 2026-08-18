# frozen_string_literal: true

require_relative "lib/atlas/validator/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-validator"
  spec.version = Atlas::Validator::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Tool and plugin validation with optional Redis reload"
  spec.description = "Validates tool definitions (syntax, schema, capabilities, secrets) and publishes reload events."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "dry-schema", "~> 1.13"
  spec.add_dependency "redis", "~> 5.4"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
