# frozen_string_literal: true

module Atlas
  module Memory
    class PruneMemories
      def initialize(store:, policy: RetentionPolicy.load, qdrant_purge: nil)
        @store = store
        @policy = policy
        @apply = ApplyRetentionPolicy.new(policy: policy)
        @qdrant_purge = qdrant_purge
      end

      def call(dry_run: false, now: Time.now.utc)
        records = if @store.respond_to?(:list_active)
                    @store.list_active
                  else
                    []
                  end
        candidates = @apply.cold_candidates(records, now: now)
        ids = candidates.map { |r| r[:id] || r["id"] }.compact

        unless dry_run
          @store.mark_forgotten(ids) if @store.respond_to?(:mark_forgotten)
          ids.each { |id| safe_purge(id) }
        end

        {
          dry_run: dry_run,
          pruned_count: ids.size,
          candidates: candidates.map { |r| summarize(r) }
        }
      end

      private

      def summarize(record)
        {
          id: record[:id] || record["id"],
          scope: "#{record[:scope] || record['scope']}:#{record[:scope_id] || record['scope_id']}",
          access_count: record[:access_count] || record["access_count"],
          updated_at: record[:updated_at] || record["updated_at"]
        }
      end

      def safe_purge(id)
        @qdrant_purge&.call(id)
      rescue StandardError
        nil
      end
    end
  end
end
