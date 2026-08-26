# frozen_string_literal: true

require_relative "lib/atlas/runtime/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-runtime"
  spec.version = Atlas::Runtime::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Interruptible agent runtime with FSM and event-sourced turns"
  spec.description = "Fiber-native runtime core: state machine, LLM streaming, tool execution loop."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "async", "~> 2.21"
  spec.add_dependency "async-http", "~> 0.89"
  spec.add_dependency "atlas-events", "~> 0.1"
  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "dry-struct", "~> 1.8"
  spec.add_dependency "dry-types", "~> 1.8"
  spec.add_dependency "redis", "~> 5.4"
  spec.add_dependency "sequel", "~> 5.88"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
