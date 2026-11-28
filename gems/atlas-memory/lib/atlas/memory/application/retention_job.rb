# frozen_string_literal: true

module Atlas
  module Memory
    class RetentionJob
      def initialize(store:, policy: RetentionPolicy.load, qdrant_purge: nil)
        @store = store
        @policy = policy
        @pruner = PruneMemories.new(store: store, policy: policy, qdrant_purge: qdrant_purge)
      end

      def prune!(dry_run: false, now: Time.now.utc)
        @pruner.call(dry_run: dry_run, now: now)
      end
    end
  end
end
