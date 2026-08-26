# frozen_string_literal: true

module Atlas
  module Supervisor
    # Chains deterministic + weakness-mining advisors with dedupe by kind.
    class CompositeImprovementAdvisor
      include Atlas::Types::ResultMixin

      def initialize(store:, thresholds: {}, llm_provider: nil, event_store: nil)
        @store = store
        @deterministic = ImprovementAdvisor.new(store: store, thresholds: thresholds)
        @weakness = LlmWeaknessAdvisor.new
        @clusterer = FailureClusterer.new(event_store: event_store, llm_provider: llm_provider)
      end

      def call(metrics:, eval_report: nil, failure_candidates: [], clusters: nil, bench_failures: nil)
        cluster_result = @clusterer.call(
          session_id: metrics.session_id,
          bench_failures: bench_failures
        )
        resolved_clusters = clusters || (cluster_result.success? ? cluster_result.value![:clusters] : [])

        proposals = @deterministic.build_proposals(
          metrics: metrics,
          eval_report: eval_report,
          failure_candidates: failure_candidates
        )
        proposals.concat(@weakness.build_proposals(clusters: resolved_clusters))
        proposals = dedupe_by_kind(proposals)

        persisted = proposals.map do |proposal|
          @store.create!(
            session_id: metrics.session_id,
            kind: proposal[:kind],
            rationale: proposal[:rationale],
            payload: proposal[:payload]
          )
        end
        success(
          proposals: persisted,
          count: persisted.length,
          clusters: resolved_clusters.map(&:to_h)
        )
      end

      def cluster(session_id:, bench_failures: nil)
        @clusterer.call(session_id: session_id, bench_failures: bench_failures)
      end

      private

      def dedupe_by_kind(proposals)
        seen = {}
        proposals.each do |proposal|
          kind = proposal[:kind]
          seen[kind] ||= proposal
        end
        seen.values
      end
    end
  end
end
