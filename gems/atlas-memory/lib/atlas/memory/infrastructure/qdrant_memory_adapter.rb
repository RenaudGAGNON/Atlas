# frozen_string_literal: true

module Atlas
  module Memory
    class QdrantMemoryAdapter
      include Atlas::Ports::MemoryStore

      def initialize(fts_store:, qdrant_url: ENV.fetch("QDRANT_URL", nil), embedder: nil, logger: nil, client: nil)
        @fts_store = fts_store
        @embedder = embedder || EmbeddingFactory.build
        @logger = logger || method(:warn_fallback)
        @fusion = ReciprocalRankFusion.new
        @client = client || build_client(qdrant_url)
        @available = @client&.ping || false
        @logger.call("QDRANT_URL unset — FTS-only recall") unless @available
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        result = @fts_store.retain(
          content: content,
          scope: scope,
          cognitive_type: cognitive_type,
          metadata: metadata
        )
        store_vector(result[:id], scope, content) if @available && result[:id]
        result
      end

      def recall(query:, scope:, limit: 10)
        fts_hits = @fts_store.recall(query: query, scope: scope, limit: limit)
        return fts_hits unless @available

        vector_hits = vector_recall(query: query, scope: scope, limit: limit)
        return fts_hits if vector_hits.empty?

        @fusion.merge(fts_hits, vector_hits, limit: limit)
      end

      def recall_scopes(query:, scopes:, limit: 10)
        if @fts_store.respond_to?(:recall_scopes)
          return @fts_store.recall_scopes(query: query, scopes: scopes, limit: limit) unless @available
        end

        scopes.flat_map { |scope| recall(query: query, scope: scope, limit: limit) }
              .uniq { |h| h[:id] }
              .first(limit)
      end

      def stats
        @fts_store.respond_to?(:stats) ? @fts_store.stats : { total: 0 }
      end

      def list_active(**kwargs)
        @fts_store.respond_to?(:list_active) ? @fts_store.list_active(**kwargs) : []
      end

      def mark_forgotten(ids)
        @fts_store.mark_forgotten(ids) if @fts_store.respond_to?(:mark_forgotten)
      end

      def reflect(job:)
        @fts_store.reflect(job: job) if @fts_store.respond_to?(:reflect)
      end

      def purge_vector(id, scope:)
        return unless @available

        collection = collection_name(scope)
        @client.delete_points(collection: collection, ids: [id])
      rescue StandardError => e
        @logger.call("Qdrant delete failed: #{e.message}")
      end

      def disable_qdrant!
        @available = false
      end

      private

      def build_client(qdrant_url)
        return nil if qdrant_url.nil? || qdrant_url.to_s.strip.empty?

        QdrantHttpClient.new(url: qdrant_url)
      end

      def collection_name(scope)
        scope_name, scope_id = parse_scope(scope)
        "atlas_#{scope_name}_#{scope_id}_d#{@embedder.dimensions}".tr("-", "_")
      end

      def parse_scope(scope)
        text = scope.to_s
        if text.include?(":")
          parts = text.split(":", 2)
          [parts[0], parts[1]]
        else
          ["global", text.empty? ? "default" : text]
        end
      end

      def store_vector(id, scope, content)
        collection = collection_name(scope)
        vector = @embedder.embed(content)
        @client.ensure_collection(collection, size: @embedder.dimensions)
        @client.upsert(
          collection: collection,
          id: id,
          vector: vector,
          payload: { scope: scope.to_s, fts_id: id }
        )
      rescue StandardError => e
        @logger.call("Qdrant upsert failed: #{e.message}")
        disable_qdrant!
      end

      def vector_recall(query:, scope:, limit:)
        collection = collection_name(scope)
        hits = @client.search(collection: collection, vector: @embedder.embed(query), limit: limit)
        hits.filter_map do |hit|
          id = hit["id"] || hit[:id]
          find_record(id)
        end
      rescue StandardError => e
        @logger.call("Qdrant search failed: #{e.message}")
        disable_qdrant!
        []
      end

      def find_record(id)
        return nil unless @fts_store.respond_to?(:find_by_id)

        @fts_store.find_by_id(id)
      end

      def warn_fallback(message)
        warn "[atlas-memory] #{message}"
      end
    end
  end
end
