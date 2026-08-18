# frozen_string_literal: true

module Atlas
  module Memory
    class RecallMemory
      include Atlas::Types::ResultMixin

      def initialize(store:)
        @store = store
      end

      def call(query:, scopes:, limit: 10)
        hits = if @store.respond_to?(:recall_scopes)
                 @store.recall_scopes(query: query, scopes: scopes, limit: limit)
               else
                 scopes.flat_map do |scope|
                   @store.recall(query: query, scope: scope, limit: limit)
                 end.take(limit)
               end
        success(hits)
      rescue StandardError => e
        failure(e)
      end
    end
  end
end
