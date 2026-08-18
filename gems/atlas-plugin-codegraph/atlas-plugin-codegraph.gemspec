# frozen_string_literal: true

require_relative "lib/atlas/plugin/codegraph/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-plugin-codegraph"
  spec.version = Atlas::Plugin::Codegraph::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]
  spec.summary = "Ruby codegraph indexer plugin for Atlas"
  spec.description = "Walks a workdir, parses Ruby class/module/method names, and writes a JSON graph."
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
