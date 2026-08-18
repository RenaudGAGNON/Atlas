# frozen_string_literal: true

require_relative "lib/atlas/events/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-events"
  spec.version = Atlas::Events::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Immutable domain events for Atlas Agent OS"
  spec.description = spec.summary
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,sig}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "dry-struct", "~> 1.8"
  spec.add_dependency "dry-types", "~> 1.8"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
