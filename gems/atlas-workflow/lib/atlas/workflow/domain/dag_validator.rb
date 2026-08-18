# frozen_string_literal: true

module Atlas
  module Workflow
    module DagValidator
      module_function

      def validate!(steps)
        graph = build_graph(steps)
        ids = steps.map(&:id)
        cycle = detect_cycle(ids, graph)
        if cycle
          return Atlas::Types::Result.failure(
            Atlas::Types::ValidationError.new("DAG cycle detected: #{cycle.join(' -> ')}")
          )
        end

        Atlas::Types::Result.success(topological_sort(steps))
      end

      def topological_sort(steps)
        graph = build_graph(steps)
        ids = steps.map(&:id)
        in_degree = ids.to_h { |id| [id, graph[id].size] }
        dependents = Hash.new { |h, k| h[k] = [] }

        graph.each do |node, deps|
          deps.each { |dep| dependents[dep] << node }
        end

        queue = in_degree.select { |_, count| count.zero? }.keys
        sorted = []

        until queue.empty?
          node = queue.shift
          sorted << node
          dependents[node].each do |dependent|
            in_degree[dependent] -= 1
            queue << dependent if in_degree[dependent].zero?
          end
        end

        sorted
      end

      def build_graph(steps)
        steps.to_h { |step| [step.id, step.depends_on.dup] }
      end

      def detect_cycle(ids, graph)
        visiting = {}
        visited = {}

        ids.each do |id|
          cycle = dfs_cycle(id, graph, visiting, visited)
          return cycle if cycle
        end

        nil
      end

      def dfs_cycle(node, graph, visiting, visited)
        return [node] if visiting[node]
        return nil if visited[node]

        visiting[node] = true
        Array(graph[node]).each do |dep|
          cycle = dfs_cycle(dep, graph, visiting, visited)
          return [node, *cycle] if cycle
        end
        visiting.delete(node)
        visited[node] = true
        nil
      end
      private_class_method :build_graph, :detect_cycle, :dfs_cycle
    end
  end
end
