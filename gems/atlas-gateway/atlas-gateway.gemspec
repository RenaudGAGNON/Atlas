# frozen_string_literal: true

require_relative "lib/atlas/gateway/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-gateway"
  spec.version = Atlas::Gateway::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Discord and external chat gateways for Atlas"
  spec.description = "Subprocess-isolated Discord adapter with JSON-line IPC and pairing."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,bin,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.bindir = "bin"
  spec.executables = ["discord_worker"]
  spec.require_paths = ["lib"]

  spec.add_dependency "async", "~> 2.21"
  spec.add_dependency "atlas-context", "~> 0.1"
  spec.add_dependency "atlas-memory", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-router", "~> 0.1"
  spec.add_dependency "atlas-runtime", "~> 0.1"
  spec.add_dependency "atlas-supervisor", "~> 0.1"
  spec.add_dependency "atlas-team", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "discordrb", "~> 3.8"
  spec.add_dependency "onnxruntime", ">= 0.9"
  spec.add_dependency "redis", "~> 5.4"
  spec.add_dependency "yaml", "~> 0.4"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
