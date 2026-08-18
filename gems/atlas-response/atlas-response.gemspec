# frozen_string_literal: true

require_relative "lib/atlas/response/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-response"
  spec.version = Atlas::Response::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Typed response DSL for Atlas tools and agents"
  spec.description = "Structured text + code responses with CLI and JSON log renderers."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-types", "~> 0.1"
  spec.metadata["rubygems_mfa_required"] = "true"
end
