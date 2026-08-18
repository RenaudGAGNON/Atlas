# frozen_string_literal: true

require "securerandom"
require "json"

module Atlas
  module Memory
    class DecisionsRepository
      def initialize(db)
        @db = db
        FailuresDb.migrate!(@db)
      end

      def create(project_id:, summary:, chosen:, rejected: [], rationale: nil, author: nil)
        id = SecureRandom.uuid
        now = Time.now.utc
        @db[FailuresDb::DECISIONS].insert(
          id: id,
          project_id: project_id.to_s,
          summary: summary.to_s,
          chosen: encode_json(chosen),
          rejected: encode_json(rejected),
          rationale: rationale,
          author: author,
          created_at: now
        )
        find(id)
      end

      def find(id)
        row = @db[FailuresDb::DECISIONS][id: id.to_s]
        row ? row_to_hash(row) : nil
      end

      def list(project_id:, limit: 1000)
        @db[FailuresDb::DECISIONS]
          .where(project_id: project_id.to_s)
          .order(Sequel.desc(:created_at))
          .limit(limit)
          .map { |row| row_to_hash(row) }
      end

      def search(project_id:, query:, limit: 10)
        ds = @db[FailuresDb::DECISIONS].where(project_id: project_id.to_s)
        q = query.to_s.strip

        rows = if q.empty?
                 ds.order(Sequel.desc(:created_at)).limit(limit).all
               elsif @db.database_type == :postgres
                 ts_query = q.split(/\s+/).map { |term| "#{term}:*" }.join(" & ")
                 ds.where(
                   Sequel.lit(
                     "to_tsvector('simple', summary || ' ' || coalesce(rationale, '')) @@ to_tsquery('simple', ?)",
                     ts_query
                   )
                 ).limit(limit).all
               else
                 terms = q.split(/\s+/).reject(&:empty?)
                 terms.each { |term| ds = ds.where(Sequel.|(Sequel.ilike(:summary, "%#{term}%"), Sequel.ilike(:rationale, "%#{term}%"))) }
                 ds.order(Sequel.desc(:created_at)).limit(limit).all
               end

        rows.map { |row| row_to_hash(row) }
      end

      private

      def row_to_hash(row)
        {
          id: row[:id],
          project_id: row[:project_id],
          summary: row[:summary],
          chosen: decode_json(row[:chosen]),
          rejected: decode_json(row[:rejected]),
          rationale: row[:rationale],
          author: row[:author],
          superseded_by: row[:superseded_by],
          created_at: row[:created_at]
        }
      end

      def encode_json(value)
        @db.database_type == :postgres ? Sequel.pg_jsonb(value) : value.to_json
      end

      def decode_json(value)
        case value
        when String then JSON.parse(value)
        else value
        end
      end
    end
  end
end
