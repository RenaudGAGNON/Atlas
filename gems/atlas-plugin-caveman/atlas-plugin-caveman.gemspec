# frozen_string_literal: true

require_relative "lib/atlas/plugin/caveman/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-plugin-caveman"
  spec.version = Atlas::Plugin::Caveman::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Caveman metadata compression plugin"
  spec.description = "Compresses volatile tool metadata in LLM prompts."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,plugin.yaml}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-plugins", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.metadata["rubygems_mfa_required"] = "true"
end
