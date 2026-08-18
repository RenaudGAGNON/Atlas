# frozen_string_literal: true

module Atlas
  module Mission
    class BmadStubPlanner
      STEPS = [
        {
          step_id: "architect_design",
          step_type: "agent",
          depends_on: [],
          payload: { role: "architect" }
        },
        {
          step_id: "developer_impl",
          step_type: "agent",
          depends_on: ["architect_design"],
          payload: { role: "developer" }
        },
        {
          step_id: "reviewer_critique",
          step_type: "agent",
          depends_on: ["developer_impl"],
          payload: {
            role: "reviewer",
            on_reject: { retry: "developer_impl", max: 2 }
          }
        }
      ].freeze

      def self.steps
        STEPS.map(&:dup)
      end

      def self.validate_dag!
        graph = STEPS.to_h { |step| [step[:step_id], step[:depends_on].dup] }
        cycle = detect_cycle(graph.keys, graph)
        if cycle
          return Atlas::Types::Result.failure(
            Atlas::Types::ValidationError.new("DAG cycle detected: #{cycle.join(' -> ')}")
          )
        end

        Atlas::Types::Result.success(STEPS)
      end

      def self.detect_cycle(ids, graph)
        visiting = {}
        visited = {}

        ids.each do |id|
          cycle = dfs_cycle(id, graph, visiting, visited)
          return cycle if cycle
        end

        nil
      end

      def self.dfs_cycle(node, graph, visiting, visited)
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

      private_class_method :detect_cycle, :dfs_cycle
    end
  end
end
