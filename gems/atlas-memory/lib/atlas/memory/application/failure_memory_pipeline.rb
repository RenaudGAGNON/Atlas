# frozen_string_literal: true

require "securerandom"

module Atlas
  module Memory
    class FailureMemoryPipeline
      include Atlas::Types::ResultMixin

      OPEN = "open"
      PROMOTED = "promoted"

      def initialize(db:, memory_store:)
        @db = db
        FailuresDb.migrate!(@db)
        @memory_store = memory_store
      end

      def capture_failure(project_id:, task_id:, attempt_id:, root_cause:, metadata: {})
        id = SecureRandom.uuid
        now = Time.now.utc
        @db[FailuresDb::FAILURES].insert(
          id: id,
          project_id: project_id.to_s,
          task_id: task_id.to_s,
          attempt_id: attempt_id.to_s,
          root_cause: root_cause.to_s,
          status: OPEN,
          metadata: encode_json(metadata),
          created_at: now,
          updated_at: now
        )
        success(id: id, status: OPEN)
      end

      def recall_rules_before_retry(project_id:, query: nil)
        rules = procedural_rules(project_id: project_id, query: query)
        success(rules: rules, injection: format_injection(rules))
      end

      def promote_to_procedural(failure_id:, preventive_rule:)
        row = @db[FailuresDb::FAILURES][id: failure_id.to_s]
        return failure(Atlas::Types::NotFoundError.new("failure #{failure_id} not found")) unless row

        rule = preventive_rule.to_s.strip
        return failure(Atlas::Types::ValidationError.new("preventive_rule required")) if rule.empty?

        scope = "project:#{row[:project_id]}"
        @memory_store.retain(
          content: rule,
          scope: scope,
          cognitive_type: :procedural,
          metadata: { kind: :procedure, source_failure_id: failure_id }
        )

        @db[FailuresDb::FAILURES].where(id: failure_id.to_s).update(
          preventive_rule: rule,
          status: PROMOTED,
          updated_at: Time.now.utc
        )

        success(failure_id: failure_id, rule: rule)
      end

      private

      def procedural_rules(project_id:, query:)
        scope = "project:#{project_id}"
        hits = @memory_store.recall(query: query.to_s, scope: scope, limit: 20)
        hits.select { |h| h[:cognitive_type] == :procedural || h["cognitive_type"] == "procedural" }
      end

      def format_injection(rules)
        return "" if rules.empty?

        lines = rules.map { |r| r[:content] || r["content"] }.compact
        "Preventive rules from prior failures:\n#{lines.map { |l| "- #{l}" }.join("\n")}"
      end

      def encode_json(value)
        @db.database_type == :postgres ? Sequel.pg_jsonb(value) : value.to_json
      end
    end
  end
end
