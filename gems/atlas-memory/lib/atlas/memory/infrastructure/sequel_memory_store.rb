# frozen_string_literal: true

module Atlas
  module Memory
    class SequelMemoryStore
      include Atlas::Ports::MemoryStore

      TABLE = MemoryDb::TABLE

      def initialize(db)
        @db = db
        MemoryDb.migrate!(@db)
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        scope_name, scope_id = parse_scope(scope)
        kind = metadata[:kind] || metadata["kind"] || Record::DEFAULT_KIND_BY_TYPE[cognitive_type.to_sym]
        record = Record.build(
          scope: scope_name,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: kind,
          content: content,
          provenance: metadata
        )

        now = Time.now.utc
        @db[TABLE].insert(
          id: record.id,
          scope: record.scope.to_s,
          scope_id: record.scope_id,
          cognitive_type: record.cognitive_type.to_s,
          kind: record.kind.to_s,
          content: record.content,
          provenance: encode_json(record.provenance),
          created_at: now,
          updated_at: now
        )

        record.to_h.merge(retained: true)
      end

      def recall(query:, scope:, limit: 10)
        scope_name, scope_id = parse_scope(scope)
        rows = fts_search(query: query.to_s, scope: scope_name, scope_id: scope_id, limit: limit)
        rows.map { |row| row_to_hash(row) }
      end

      def recall_scopes(query:, scopes:, limit: 10)
        scopes.flat_map do |entry|
          scope_name, scope_id = parse_scope(entry)
          fts_search(query: query.to_s, scope: scope_name, scope_id: scope_id, limit: limit)
        end.map { |row| row_to_hash(row) }.take(limit)
      end

      def find_by_id(id)
        row = @db[TABLE][id: id.to_s]
        row ? row_to_hash(row) : nil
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

      def fts_search(query:, scope:, scope_id:, limit:)
        ds = @db[TABLE].where(scope: scope.to_s, scope_id: scope_id.to_s)

        if query.strip.empty?
          return ds.order(Sequel.desc(:updated_at)).limit(limit).all
        end

        if @db.database_type == :postgres
          ts_query = query.split(/\s+/).map { |term| "#{term}:*" }.join(" & ")
          ds.where(
            Sequel.lit("to_tsvector('simple', content) @@ to_tsquery('simple', ?)", ts_query)
          ).limit(limit).all
        else
          terms = query.split(/\s+/).reject(&:empty?)
          terms.each { |term| ds = ds.where(Sequel.ilike(:content, "%#{term}%")) }
          ds.order(Sequel.desc(:updated_at)).limit(limit).all
        end
      end

      def row_to_hash(row)
        {
          id: row[:id],
          scope: row[:scope].to_sym,
          scope_id: row[:scope_id],
          cognitive_type: row[:cognitive_type].to_sym,
          kind: row[:kind].to_sym,
          content: row[:content],
          provenance: decode_json(row[:provenance]),
          created_at: row[:created_at],
          updated_at: row[:updated_at]
        }
      end

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def decode_json(value)
        case value
        when String
          JSON.parse(value)
        else
          value
        end
      end
    end
  end
end

require "json"
