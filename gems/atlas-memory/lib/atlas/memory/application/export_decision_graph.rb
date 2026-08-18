# frozen_string_literal: true

module Atlas
  module Memory
    class ExportDecisionGraph
      include Atlas::Types::ResultMixin

      def initialize(graph_store:, decisions_repo:)
        @graph_store = graph_store
        @decisions_repo = decisions_repo
      end

      def call(project_id:)
        pid = project_id.to_s
        raise Atlas::Types::ValidationError, "project_id required" if pid.empty?

        neo4j = neo4j_snapshot(pid)
        return success(neo4j) if neo4j && neo4j[:nodes].any? { |node| node[:type] == "decision" }

        success(postgres_snapshot(pid))
      end

      private

      def neo4j_snapshot(project_id)
        return unless @graph_store.available?

        snapshot = @graph_store.export_graph(project_id: project_id)
        snapshot if snapshot.is_a?(Hash)
      rescue StandardError
        nil
      end

      def postgres_snapshot(project_id)
        PostgresGraphBuilder.new(decisions_repo: @decisions_repo, project_id: project_id).call
      end
    end
  end
end
