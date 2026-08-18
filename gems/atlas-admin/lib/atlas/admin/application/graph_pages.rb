# frozen_string_literal: true

module Atlas
  module Admin
    class GraphPages
      def initialize(graph_store:, decisions_repo:)
        @graph_store = graph_store
        @decisions_repo = decisions_repo
      end

      def json(project_id)
        export_graph(project_id)
      end

      def html(project_id)
        snapshot = export_graph(project_id)
        Atlas::Memory::RenderDecisionGraphHtml.new.call(
          project_id: Rack::Utils.unescape(project_id),
          nodes: snapshot[:nodes],
          edges: snapshot[:edges],
          source: snapshot[:source]
        )
      end

      private

      def export_graph(project_id)
        result = Atlas::Memory::ExportDecisionGraph.new(
          graph_store: @graph_store,
          decisions_repo: @decisions_repo
        ).call(project_id: Rack::Utils.unescape(project_id))
        result.value!
      end
    end
  end
end
