# frozen_string_literal: true

require "atlas/plugins"
require_relative "codegraph/version"
require_relative "codegraph/indexer"
require_relative "codegraph/query"

module Atlas
  module Plugin
    module Codegraph
    end
  end
end

Atlas::Plugin.register :codegraph do |ctx|
  ctx.manifest(name: "codegraph", version: Atlas::Plugin::Codegraph::VERSION)
end
