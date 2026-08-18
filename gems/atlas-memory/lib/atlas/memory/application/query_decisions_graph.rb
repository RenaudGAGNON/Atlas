# frozen_string_literal: true

module Atlas
  module Memory
    class QueryDecisionsGraph
      include Atlas::Types::ResultMixin

      def initialize(graph_store:, decisions_repo:)
        @graph_store = graph_store
        @decisions_repo = decisions_repo
      end

      def call(project_id:, query:, limit: 10)
        pid = project_id.to_s
        q = query.to_s.strip
        raise Atlas::Types::ValidationError, "project_id required" if pid.empty?
        raise Atlas::Types::ValidationError, "query required" if q.empty?

        hits = if @graph_store.available?
                 @graph_store.query_rationale(project_id: pid, query: q, limit: limit)
               else
                 pg_hits(project_id: pid, query: q, limit: limit)
               end

        success(hits: hits, source: hits.first&.dig(:source) || (@graph_store.available? ? :neo4j : :postgres))
      end

      private

      def pg_hits(project_id:, query:, limit:)
        @decisions_repo.search(project_id: project_id, query: query, limit: limit).map do |row|
          {
            id: row[:id],
            summary: row[:summary],
            rationale: row[:rationale],
            rejected: Array(row[:rejected]),
            source: :postgres
          }
        end
      end
    end
  end
end
