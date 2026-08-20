# frozen_string_literal: true

require_relative "lib/atlas/mcp/version"

Gem::Specification.new do |spec|
  spec.name = "atlas-mcp"
  spec.version = Atlas::Mcp::VERSION
  spec.authors = ["Atlas Contributors"]
  spec.email = ["dev@atlas.local"]
  spec.summary = "MCP stdio/HTTP plugin host for Atlas"
  spec.description = "Talks to MCP servers over stdio or HTTP JSON-RPC, discovers tools, and registers them into ToolRegistry."
  spec.homepage = "https://github.com/atlas/atlas"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0.0"

  spec.files = Dir.chdir(__dir__) do
    Dir.glob("{lib,README.md}/**/*").select { |f| File.file?(f) }
  end
  spec.require_paths = ["lib"]

  spec.add_dependency "atlas-ports", "~> 0.1"
  spec.add_dependency "atlas-response", "~> 0.1"
  spec.add_dependency "atlas-tools", "~> 0.1"
  spec.add_dependency "atlas-types", "~> 0.1"
  spec.add_dependency "yaml", "~> 0.4"
  spec.metadata["rubygems_mfa_required"] = "true"
end
