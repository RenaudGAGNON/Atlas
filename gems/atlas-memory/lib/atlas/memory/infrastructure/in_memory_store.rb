# frozen_string_literal: true

module Atlas
  module Memory
    class InMemoryStore
      include Atlas::Ports::MemoryStore

      def initialize(policy: RetentionPolicy.load)
        @records = []
        @policy = policy
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        scope_name, scope_id = parse_scope(scope)
        provenance = (metadata || {}).dup
        kind = provenance.delete(:kind) || provenance.delete("kind")
        draft = Record.build(
          scope: scope_name,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: kind,
          content: content,
          provenance: provenance,
          importance_score: @policy.initial_importance(provenance)
        )
        expires = @policy.expires_at_for(draft.to_h)
        record = Record.build(
          id: draft.id,
          scope: draft.scope,
          scope_id: draft.scope_id,
          cognitive_type: draft.cognitive_type,
          kind: draft.kind,
          content: draft.content,
          provenance: draft.provenance,
          importance_score: draft.importance_score,
          expires_at: expires
        )
        @records << record
        record.to_h.merge(retained: true, expires_at: expires)
      end

      def recall(query:, scope:, limit: 10)
        scope_name, scope_id = parse_scope(scope)
        terms = query.to_s.downcase.split(/\s+/).reject(&:empty?)

        hits = @records
               .select { |r| r.status == :active }
               .select { |r| r.scope == scope_name && r.scope_id == scope_id.to_s }
               .select { |r| terms.empty? || terms.all? { |t| r.content.downcase.include?(t) } }
               .map(&:to_h)

        track_access!(hits)
        rerank(hits).first(limit)
      end

      def recall_scopes(query:, scopes:, limit: 10)
        hits = scopes.flat_map { |entry| recall(query: query, scope: entry, limit: limit) }
        hits.uniq { |h| h[:id] }.then { |list| rerank(list).first(limit) }
      end

      def find_by_id(id)
        @records.find { |r| r.id == id.to_s }&.to_h
      end

      def stats
        counts = Hash.new { |h, k| h[k] = Hash.new(0) }
        @records.each { |r| counts[r.status.to_s][r.scope.to_s] += 1 }
        active = @records.select { |r| r.status == :active }
        avg = active.empty? ? 0.0 : active.sum(&:access_count).to_f / active.size
        { by_status: counts, total: @records.size, avg_access_count: avg }
      end

      def list_active(limit: 10_000)
        @records.select { |r| r.status == :active }.first(limit).map(&:to_h)
      end

      def mark_forgotten(ids)
        idset = ids.map(&:to_s)
        @records.each do |r|
          next unless idset.include?(r.id)

          r.instance_variable_set(:@status, :forgotten)
        end
        idset.size
      end

      private

      def parse_scope(scope)
        text = scope.to_s
        if text.include?(":")
          parts = text.split(":", 2)
          [parts[0].to_sym, parts[1]]
        else
          [:global, text.empty? ? "default" : text]
        end
      end

      def track_access!(hits)
        now = Time.now.utc
        hits.each do |hit|
          record = @records.find { |r| r.id == hit[:id] }
          next unless record

          record.instance_variable_set(:@access_count, record.access_count + 1)
          record.instance_variable_set(:@last_accessed_at, now)
          hit[:access_count] = record.access_count
          hit[:last_accessed_at] = now
        end
      end

      def rerank(hits)
        min = @policy.min_recall_score
        scored = hits.map do |hit|
          score = RetentionScore.call(hit, policy: @policy)
          hit.merge(retention_score: score)
        end
        scored.select { |h| h[:retention_score] >= min }
              .sort_by { |h| -h[:retention_score] }
      end
    end
  end
end
