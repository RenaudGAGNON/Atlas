# frozen_string_literal: true

module Atlas
  module Memory
    class GraphExportMapper
      def initialize(project_id:, rows:)
        @project_id = project_id.to_s
        @rows = Array(rows)
      end

      def call
        nodes = [{ id: project_node_id, label: @project_id, type: "project" }]
        edges = []
        seen = { project_node_id => true }

        @rows.each { |row| append_row!(nodes, edges, seen, row) }

        { nodes: nodes, edges: edges, source: :neo4j }
      end

      private

      def append_row!(nodes, edges, seen, row)
        values = row_values(row)
        decision_id = values[0].to_s
        return if decision_id.empty?

        node_id = "decision:#{decision_id}"
        unless seen[node_id]
          nodes << { id: node_id, label: values[1].to_s, type: "decision" }
          seen[node_id] = true
          edges << { from: node_id, to: project_node_id, type: "IN_PROJECT" }
        end

        append_option!(nodes, edges, seen, decision_id: node_id, values: values)
      end

      def project_node_id
        "project:#{@project_id}"
      end

      def row_values(row)
        row["row"] || row[:row] || []
      end

      def append_option!(nodes, edges, seen, decision_id:, values:)
        rel_type = values[3].to_s
        option_key = values[4].to_s
        return if option_key.empty?

        option_id = "option:#{option_key}"
        unless seen[option_id]
          nodes << { id: option_id, label: (values[5] || option_key).to_s, type: "option" }
          seen[option_id] = true
        end
        edges << { from: decision_id, to: option_id, type: rel_type.empty? ? "RELATED" : rel_type }
      end
    end
  end
end
