# frozen_string_literal: true

module Atlas
  module Memory
    class QdrantMemoryAdapter
      include Atlas::Ports::MemoryStore

      def initialize(fts_store:, qdrant_url: ENV["QDRANT_URL"], embedder: HashEmbedding.new, logger: nil)
        @fts_store = fts_store
        @qdrant_url = qdrant_url
        @embedder = embedder
        @logger = logger || method(:warn_fallback)
        @vectors = {}
        @available = qdrant_available?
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
        if @available
          vector_hits = vector_recall(query: query, scope: scope, limit: limit)
          return vector_hits unless vector_hits.empty?
        end

        @fts_store.recall(query: query, scope: scope, limit: limit)
      end

      def disable_qdrant!
        @available = false
      end

      private

      def qdrant_available?
        return false if @qdrant_url.nil? || @qdrant_url.strip.empty?

        uri = URI.parse(@qdrant_url)
        Net::HTTP.start(uri.host, uri.port, open_timeout: 0.5, read_timeout: 0.5) do |http|
          http.get("/").is_a?(Net::HTTPSuccess)
        end
      rescue StandardError
        false
      end

      def collection_name(scope)
        scope_name, scope_id = parse_scope(scope)
        "atlas_#{scope_name}_#{scope_id}".tr("-", "_")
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
        @vectors[collection] ||= {}
        @vectors[collection][id] = @embedder.embed(content)
      end

      def vector_recall(query:, scope:, limit:)
        collection = collection_name(scope)
        bucket = @vectors[collection] || {}
        return [] if bucket.empty?

        query_vec = @embedder.embed(query)
        ranked = bucket.map do |id, vec|
          [id, cosine_similarity(query_vec, vec)]
        end.sort_by { |(_, score)| -score }.take(limit)

        ranked.filter_map do |(id, _score)|
          row = find_record(id)
          row if row
        end
      end

      def find_record(id)
        return nil unless @fts_store.respond_to?(:find_by_id)

        @fts_store.find_by_id(id)
      end

      def cosine_similarity(a, b)
        dot = a.zip(b).sum { |x, y| x * y }
        mag_a = Math.sqrt(a.sum { |x| x * x })
        mag_b = Math.sqrt(b.sum { |x| x * x })
        return 0.0 if mag_a.zero? || mag_b.zero?

        dot / (mag_a * mag_b)
      end

      def warn_fallback(message)
        warn "[atlas-memory] #{message}"
      end
    end
  end
end

require "net/http"
require "uri"
