# frozen_string_literal: true

module Atlas
  module Memory
    class SyncDecisionsToGraph
      include Atlas::Types::ResultMixin

      SyncReport = Data.define(:project_id, :synced, :skipped, :graph_available)

      def initialize(decisions_repo:, graph_store:)
        @decisions_repo = decisions_repo
        @graph_store = graph_store
      end

      def call(project_id:)
        pid = project_id.to_s
        raise Atlas::Types::ValidationError, "project_id required" if pid.empty?

        unless @graph_store.available?
          return success(SyncReport.new(project_id: pid, synced: 0, skipped: 0, graph_available: false))
        end

        decisions = @decisions_repo.list(project_id: pid)
        synced = 0
        skipped = 0

        decisions.each do |decision|
          if @graph_store.sync_decision(decision: decision)
            synced += 1
          else
            skipped += 1
          end
        end

        success(SyncReport.new(project_id: pid, synced: synced, skipped: skipped, graph_available: true))
      end
    end
  end
end
