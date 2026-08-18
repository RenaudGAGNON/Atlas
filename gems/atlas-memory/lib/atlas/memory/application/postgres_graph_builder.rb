# frozen_string_literal: true

module Atlas
  module Memory
    class PostgresGraphBuilder
      def initialize(decisions_repo:, project_id:)
        @decisions_repo = decisions_repo
        @project_id = project_id.to_s
      end

      def call
        nodes = [{ id: project_node_id, label: @project_id, type: "project" }]
        edges = []
        seen = { project_node_id => true }

        @decisions_repo.list(project_id: @project_id).each do |decision|
          append_decision!(nodes, edges, seen, decision)
        end

        { nodes: nodes, edges: edges, source: :postgres }
      end

      private

      def project_node_id
        "project:#{@project_id}"
      end

      def append_decision!(nodes, edges, seen, decision)
        node_id = "decision:#{decision[:id]}"
        add_node(nodes, seen, id: node_id, label: decision[:summary].to_s, type: "decision")
        edges << { from: node_id, to: project_node_id, type: "IN_PROJECT" }
        append_chosen!(nodes, edges, seen, node_id, decision[:chosen])
        append_rejected!(nodes, edges, seen, node_id, decision[:rejected])
      end

      def append_chosen!(nodes, edges, seen, decision_id, chosen)
        options_from(chosen).each do |option|
          option_id = add_option(nodes, seen, option)
          edges << { from: decision_id, to: option_id, type: "CHOSE" }
        end
      end

      def append_rejected!(nodes, edges, seen, decision_id, rejected)
        Array(rejected).each do |entry|
          option = rejected_option(entry)
          option_id = add_option(nodes, seen, option)
          edges << { from: decision_id, to: option_id, type: "REJECTED" }
        end
      end

      def options_from(chosen)
        case chosen
        when Hash
          chosen.map { |key, value| { key: key.to_s, label: value.to_s } }
        when Array
          chosen.map { |value| { key: value.to_s, label: value.to_s } }
        when nil
          []
        else
          [{ key: "chosen", label: chosen.to_s }]
        end
      end

      def rejected_option(entry)
        case entry
        when Hash
          key = entry["option"] || entry[:option] || entry["key"] || entry[:key] || "unknown"
          { key: key.to_s, label: key.to_s }
        else
          { key: entry.to_s, label: entry.to_s }
        end
      end

      def add_option(nodes, seen, option)
        option_id = "option:#{option[:key]}"
        add_node(nodes, seen, id: option_id, label: option[:label], type: "option")
        option_id
      end

      def add_node(nodes, seen, id:, label:, type:)
        return if seen[id]

        nodes << { id: id, label: label, type: type }
        seen[id] = true
      end
    end
  end
end
