# frozen_string_literal: true

module Atlas
  module Memory
    module MemoryProviderFactory
      module_function

      def build(db, hindsight_url: ENV.fetch("HINDSIGHT_URL", nil))
        fts = SequelMemoryStore.new(db)
        store = QdrantMemoryAdapter.new(fts_store: fts)

        return store if hindsight_url.nil? || hindsight_url.to_s.strip.empty?

        HindsightAdapter.new(url: hindsight_url, fallback: store)
      end

      def hindsight_enabled?
        url = ENV.fetch("HINDSIGHT_URL", nil)
        !url.nil? && !url.to_s.strip.empty?
      end
    end
  end
end
