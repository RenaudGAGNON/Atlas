# frozen_string_literal: true

require "json"

module Atlas
  module Memory
    class SequelMemoryStore
      include Atlas::Ports::MemoryStore

      TABLE = MemoryDb::TABLE

      def initialize(db, policy: nil)
        @db = db
        @policy = policy || RetentionPolicy.load
        MemoryDb.migrate!(@db)
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        scope_name, scope_id = parse_scope(scope)
        kind = metadata[:kind] || metadata["kind"] || Record::DEFAULT_KIND_BY_TYPE[cognitive_type.to_sym]
        provenance = (metadata || {}).dup
        provenance.delete(:kind)
        provenance.delete("kind")
        provenance = Provenance.soft_normalize(provenance)

        record = Record.build(
          scope: scope_name,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: kind,
          content: content,
          provenance: provenance,
          importance_score: @policy.initial_importance(provenance)
        )
        expires = @policy.expires_at_for(record.to_h)

        now = Time.now.utc
        @db[TABLE].insert(
          id: record.id,
          scope: record.scope.to_s,
          scope_id: record.scope_id,
          cognitive_type: record.cognitive_type.to_s,
          kind: record.kind.to_s,
          content: record.content,
          provenance: encode_json(record.provenance),
          status: "active",
          access_count: 0,
          last_accessed_at: nil,
          expires_at: expires,
          importance_score: record.importance_score,
          created_at: now,
          updated_at: now
        )

        record.to_h.merge(retained: true, expires_at: expires)
      end

      def recall(query:, scope:, limit: 10)
        scope_name, scope_id = parse_scope(scope)
        rows = fts_search(query: query.to_s, scope: scope_name, scope_id: scope_id, limit: limit)
        hits = rows.map { |row| row_to_hash(row) }
        track_access!(hits)
        rerank(hits).first(limit)
      end

      def recall_scopes(query:, scopes:, limit: 10)
        hits = scopes.flat_map do |entry|
          scope_name, scope_id = parse_scope(entry)
          fts_search(query: query.to_s, scope: scope_name, scope_id: scope_id, limit: limit)
        end.map { |row| row_to_hash(row) }
        track_access!(hits)
        rerank(hits).first(limit)
      end

      def find_by_id(id)
        row = @db[TABLE][id: id.to_s]
        row ? row_to_hash(row) : nil
      end

      def stats
        counts = Hash.new { |h, k| h[k] = Hash.new(0) }
        @db[TABLE].group_and_count(:status, :scope).each do |row|
          counts[row[:status].to_s][row[:scope].to_s] = row[:count]
        end
        {
          by_status: counts,
          total: @db[TABLE].count,
          avg_access_count: @db[TABLE].where(status: "active").avg(:access_count).to_f
        }
      end

      def list_active(limit: 10_000)
        @db[TABLE].where(status: "active").limit(limit).all.map { |row| row_to_hash(row) }
      end

      def mark_forgotten(ids)
        return 0 if ids.nil? || ids.empty?

        now = Time.now.utc
        @db[TABLE].where(id: ids.map(&:to_s)).update(status: "forgotten", updated_at: now)
      end

      def mark_archived(ids)
        return 0 if ids.nil? || ids.empty?

        now = Time.now.utc
        @db[TABLE].where(id: ids.map(&:to_s)).update(status: "archived", updated_at: now)
      end

      # Local consolidation: promote conversation memories into project, then archive them.
      def reflect(job:)
        project_id = (job[:project_id] || job["project_id"]).to_s
        return { reflected: 0 } if project_id.empty?

        rows = active_dataset.where(scope: "conversation").all
        promoted = 0
        archive_ids = []
        rows.each do |row|
          hash = row_to_hash(row)
          provenance = hash[:provenance].is_a?(Hash) ? hash[:provenance].transform_keys(&:to_s) : {}
          next unless provenance["project_id"].to_s == project_id || provenance["project"].to_s == project_id

          retain(
            content: hash[:content],
            scope: "project:#{project_id}",
            cognitive_type: :semantic,
            metadata: provenance.merge("source" => "reflect", "kind" => hash[:kind])
          )
          archive_ids << hash[:id]
          promoted += 1
        end
        mark_archived(archive_ids)
        { reflected: promoted, archived: archive_ids.size }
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

      def active_dataset
        @db[TABLE].where(status: "active")
      end

      def fts_search(query:, scope:, scope_id:, limit:)
        ds = active_dataset.where(scope: scope.to_s, scope_id: scope_id.to_s)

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

      def track_access!(hits)
        ids = hits.filter_map { |h| h[:id] }.uniq
        return if ids.empty?

        now = Time.now.utc
        @db[TABLE].where(id: ids).update(
          access_count: Sequel[:access_count] + 1,
          last_accessed_at: now
        )
        hits.each do |hit|
          hit[:access_count] = hit[:access_count].to_i + 1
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

      def row_to_hash(row)
        {
          id: row[:id],
          scope: row[:scope].to_sym,
          scope_id: row[:scope_id],
          cognitive_type: row[:cognitive_type].to_sym,
          kind: row[:kind].to_sym,
          content: row[:content],
          provenance: decode_json(row[:provenance]),
          status: (row[:status] || "active").to_sym,
          access_count: (row[:access_count] || 0).to_i,
          last_accessed_at: row[:last_accessed_at],
          expires_at: row[:expires_at],
          importance_score: (row[:importance_score] || 0.5).to_f,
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
