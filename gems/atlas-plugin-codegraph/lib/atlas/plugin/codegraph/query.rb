# frozen_string_literal: true

require "atlas/types"
require "json"

module Atlas
  module Plugin
    module Codegraph
      class Query
        def initialize(path:)
          @path = path
        end

        def call(name:)
          raise Atlas::Types::NotFoundError, "codegraph not indexed" unless @path && File.file?(@path)

          graph = JSON.parse(File.read(@path), symbolize_names: true)
          needle = name.to_s
          hits = Array(graph[:nodes]).select { |node| node[:name].to_s.include?(needle) }
          { query: needle, hits: hits, count: hits.size }
        end
      end
    end
  end
end
