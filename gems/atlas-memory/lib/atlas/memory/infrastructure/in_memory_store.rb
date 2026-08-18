# frozen_string_literal: true

module Atlas
  module Memory
    class InMemoryStore
      include Atlas::Ports::MemoryStore

      def initialize
        @records = []
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        scope_name, scope_id = parse_scope(scope)
        record = Record.build(
          scope: scope_name,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: metadata[:kind] || metadata["kind"],
          content: content,
          provenance: metadata
        )
        @records << record
        record.to_h.merge(retained: true)
      end

      def recall(query:, scope:, limit: 10)
        scope_name, scope_id = parse_scope(scope)
        terms = query.to_s.downcase.split(/\s+/).reject(&:empty?)

        @records
          .select { |r| r.scope == scope_name && r.scope_id == scope_id.to_s }
          .select { |r| terms.empty? || terms.all? { |t| r.content.downcase.include?(t) } }
          .take(limit)
          .map(&:to_h)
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
    end
  end
end
