# frozen_string_literal: true

require "fileutils"
require "json"
require "ripper"

module Atlas
  module Plugin
    module Codegraph
      class Indexer
        SKIP_SEGMENTS = %w[.git vendor node_modules tmp bundle].freeze

        def initialize(root:)
          @root = File.expand_path(root)
        end

        def call
          nodes = []
          edges = []
          ruby_files.each do |path|
            rel = relative(path)
            file_id = "file:#{rel}"
            nodes << { id: file_id, kind: "file", name: rel, path: rel }
            parse_file(path, file_id, nodes, edges)
          end
          { nodes: nodes, edges: edges }
        end

        def write!(destination = default_destination)
          graph = call
          FileUtils.mkdir_p(File.dirname(destination))
          File.write(destination, JSON.pretty_generate(graph))
          graph.merge(path: destination)
        end

        private

        def default_destination
          File.join(@root, ".atlas", "codegraph.json")
        end

        def ruby_files
          Dir.glob(File.join(@root, "**/*.rb")).select { |path| indexable?(path) }.sort
        end

        def indexable?(path)
          rel = relative(path)
          SKIP_SEGMENTS.none? { |segment| rel.split(File::SEPARATOR).include?(segment) }
        end

        def relative(path)
          path.delete_prefix("#{@root}/")
        end

        def parse_file(path, file_id, nodes, edges)
          source = File.read(path)
          sexp = Ripper.sexp(source)
          if sexp
            walk(sexp, nodes, edges, namespace: [], parent_id: file_id)
          else
            parse_with_regex(source, file_id, nodes, edges)
          end
        end

        def walk(node, nodes, edges, namespace:, parent_id:)
          return unless node.is_a?(Array)

          case node[0]
          when :class, :module
            kind = node[0].to_s
            name = extract_const(node[1])
            qualified = [*namespace, name].join("::")
            id = "#{kind}:#{qualified}"
            nodes << { id: id, kind: kind, name: qualified }
            edges << { from: parent_id, to: id, kind: "contains" }
            body = kind == "class" ? node[3] : node[2]
            walk(body, nodes, edges, namespace: namespace + [name], parent_id: id)
          when :def
            record_method(nodes, edges, namespace, parent_id, method_name(node[1]))
          when :defs
            record_method(nodes, edges, namespace, parent_id, "self.#{method_name(node[3])}")
          else
            node.each do |child|
              walk(child, nodes, edges, namespace: namespace, parent_id: parent_id) if child.is_a?(Array)
            end
          end
        end

        def record_method(nodes, edges, namespace, parent_id, name)
          owner = namespace.join("::")
          qualified = owner.empty? ? name : "#{owner}##{name}"
          id = "method:#{qualified}"
          nodes << { id: id, kind: "method", name: name, owner: owner }
          edges << { from: parent_id, to: id, kind: "defines" }
        end

        def method_name(node)
          node.is_a?(Array) ? node[1].to_s : node.to_s
        end

        def extract_const(node)
          return node.to_s unless node.is_a?(Array)

          case node[0]
          when :const_ref, :var_ref then extract_const(node[1])
          when :@const then node[1]
          when :const_path_ref then "#{extract_const(node[1])}::#{extract_const(node[2])}"
          else node[1].is_a?(String) ? node[1] : extract_const(node[1])
          end
        end

        def parse_with_regex(source, file_id, nodes, edges)
          namespace = []
          parent_ids = [file_id]
          source.each_line do |line|
            if (match = line.match(/^\s*(class|module)\s+([A-Z][\w:]*)/))
              kind = match[1]
              name = match[2]
              qualified = [*namespace, name].join("::")
              id = "#{kind}:#{qualified}"
              nodes << { id: id, kind: kind, name: qualified }
              edges << { from: parent_ids.last, to: id, kind: "contains" }
              namespace << name
              parent_ids << id
            elsif (match = line.match(/^\s*def\s+(self\.)?([\w?!]+)/))
              name = [match[1], match[2]].join
              record_method(nodes, edges, namespace, parent_ids.last, name)
            end
          end
        end
      end
    end
  end
end
