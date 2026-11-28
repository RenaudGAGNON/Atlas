# frozen_string_literal: true

module Atlas
  module Memory
    class MultiScopeRecall
      include Atlas::Types::ResultMixin

      DEFAULT_WEIGHTS = [
        [:agent, 0.20],
        [:project, 0.55],
        [:global, 0.25]
      ].freeze

      def initialize(store:, policy: RetentionPolicy.load)
        @store = store
        @policy = policy
      end

      # scopes_with_weights: [["agent:architect", 0.2], ["project:x", 0.55], ...]
      def call(query:, scopes_with_weights:, limit: 20, token_budget: 2500, gate_auto: true)
        weights = normalize_weights(scopes_with_weights)
        per_scope_limit = [limit, 5].max

        buckets = weights.map do |scope, weight|
          hits = recall_one(query: query, scope: scope, limit: per_scope_limit)
          hits = hits.select { |h| Provenance.auto_recall_allowed?(h) } if gate_auto
          budget = [(token_budget * weight).floor, 1].max
          { scope: scope, weight: weight, budget: budget, hits: hits }
        end

        packed = pack_buckets(buckets, limit: limit)
        success(packed)
      rescue StandardError => e
        failure(e)
      end

      private

      def normalize_weights(entries)
        list = Array(entries).map do |entry|
          if entry.is_a?(Array)
            [entry[0].to_s, entry[1].to_f]
          else
            [entry.to_s, 1.0]
          end
        end
        total = list.sum { |_, w| w }
        total = 1.0 if total <= 0
        list.map { |scope, w| [scope, w / total] }
      end

      def recall_one(query:, scope:, limit:)
        hits = @store.recall(query: query, scope: scope, limit: limit)
        Array(hits).map do |hit|
          hit.is_a?(Hash) ? hit : { content: hit.to_s }
        end
      end

      def pack_buckets(buckets, limit:)
        selected = []
        buckets.each do |bucket|
          used = 0
          bucket[:hits].each do |hit|
            break if selected.size >= limit

            text = (hit[:content] || hit["content"]).to_s
            cost = [text.length / 4, 1].max
            next if used + cost > bucket[:budget] && used.positive?

            selected << hit.merge(recall_scope: bucket[:scope], retention_score: score(hit))
            used += cost
          end
        end
        selected.sort_by { |h| -(h[:retention_score] || 0) }.first(limit)
      end

      def score(hit)
        hit[:retention_score] || RetentionScore.call(hit, policy: @policy)
      end
    end
  end
end
