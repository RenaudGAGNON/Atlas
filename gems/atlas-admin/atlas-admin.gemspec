# frozen_string_literal: true

require_relative "lib/atlas/admin/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-admin"
  spec.version = Atlas::Admin::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]
  spec.summary = "Operator HTTP API and web shell for Atlas"
  spec.description = "Private operator platform: REST /v1, SSE live events, web chat, plugin admin extensions."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,public,web,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-mission", "~> 0.1"
  spec.add_dependency "atlas-memory", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-runtime", "~> 0.1"
  spec.add_dependency "atlas-supervisor", "~> 0.1"
  spec.add_dependency "atlas-plugins", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-team", "~> 0.1"
  spec.add_dependency "atlas-gateway", "~> 0.1"
  spec.add_dependency "atlas-context", "~> 0.1"
  spec.add_dependency "atlas-swarm", "~> 0.1"
  spec.add_dependency "rack", "~> 3.1"
  spec.add_dependency "webrick", "~> 1.9"
  spec.add_dependency "puma", "~> 6.5"
  spec.metadata["rubygems_mfa_required"] = "true"
end
