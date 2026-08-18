# frozen_string_literal: true

module Atlas
  module Ports
    # Decision graph sync/query port — implemented by atlas-memory Neo4j adapter.
    module DecisionGraphStore
      def available?
        raise NotImplementedError, "#{self.class}#available?"
      end

      def sync_decision(decision:)
        raise NotImplementedError, "#{self.class}#sync_decision"
      end

      def query_rationale(project_id:, query:, limit: 10)
        raise NotImplementedError, "#{self.class}#query_rationale"
      end

      def export_graph(project_id:)
        raise NotImplementedError, "#{self.class}#export_graph"
      end
    end
  end
end
