# frozen_string_literal: true

require_relative "lib/atlas/plugin/hermes_fc/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-plugin-hermes-fc"
  spec.version = Atlas::Plugin::HermesFc::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]

  spec.summary = "Hermes XML function calling format plugin"
  spec.description = "Formats and parses Hermes-style XML tool calls."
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
