# frozen_string_literal: true

require_relative "lib/atlas/swarm/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-swarm"
  spec.version = Atlas::Swarm::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Single-host Swarm lite for Atlas (no fleet, no discovery)"
  spec.description = "Same-host agent registry and task offer/claim. Not a multi-host fleet."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-mission", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
