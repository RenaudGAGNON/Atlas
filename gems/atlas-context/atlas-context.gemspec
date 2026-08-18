# frozen_string_literal: true

require_relative "lib/atlas/context/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-context"
  spec.version = Atlas::Context::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Context budget — token allocation and packing before LLM calls"
  spec.description = "BuildContext use case with slot budgets, packing policies, and observability."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "zeitwerk", "~> 2.7"
  spec.metadata["rubygems_mfa_required"] = "true"
end
