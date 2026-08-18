# frozen_string_literal: true

module Atlas
  module Memory
    class NullDecisionGraphAdapter
      include Atlas::Ports::DecisionGraphStore

      def available?
        false
      end

      def sync_decision(decision:)
        false
      end

      def query_rationale(project_id:, query:, limit: 10)
        []
      end

      def export_graph(project_id:)
        { nodes: [], edges: [], source: :unavailable }
      end
    end
  end
end
