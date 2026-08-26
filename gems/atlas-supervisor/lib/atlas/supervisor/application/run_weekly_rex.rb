# frozen_string_literal: true

module Atlas
  module Supervisor
    # Orchestrates digest → report → optional PR for weekly REX.
    class RunWeeklyRex
      include Atlas::Types::ResultMixin

      def initialize(db:, repo_root: Dir.pwd, llm_provider: nil)
        @db = db
        @repo_root = repo_root
        @llm_provider = llm_provider
      end

      def call(days: 7, dry_run: false, no_pr: false, no_llm: false)
        store = ensure_event_store
        return failure(Atlas::Types::ValidationError.new("runtime_events unavailable")) unless store

        digest_result = WeeklyActivityDigest.new(event_store: store).call(days: days)
        return digest_result if digest_result.failure?

        digest = digest_result.value!
        provider = no_llm ? nil : (@llm_provider || default_provider)
        report_result = RexReportBuilder.new(llm_provider: provider).call(digest: digest)
        return report_result if report_result.failure?

        report = report_result.value!
        publish = RexPrPublisher.new(repo_root: @repo_root).call(
          markdown: report[:markdown],
          week_label: report[:week_label],
          suggestions: report[:suggestions],
          dry_run: dry_run,
          no_pr: no_pr
        )
        return publish if publish.failure?

        success(
          digest: serialize_digest(digest),
          report: report,
          publish: publish.value!
        )
      end

      private

      def serialize_digest(digest)
        {
          since: digest.since.utc.iso8601,
          until_time: digest.until_time.utc.iso8601,
          session_count: digest.session_count,
          total_tokens_est: digest.total_tokens_est,
          avg_cost_per_turn: digest.avg_cost_per_turn,
          total_subagents: digest.total_subagents,
          counts_by_kind: digest.counts_by_kind,
          top_roles: digest.top_roles,
          sessions: digest.sessions,
          suggestions: digest.suggestions
        }
      end

      def ensure_event_store
        return nil unless @db

        unless @db.table_exists?(:runtime_events)
          @db.create_table?(:runtime_events) do
            primary_key :id
            String :session_id, null: false
            String :turn_id, null: false
            String :kind, null: false, text: true
            String :payload, null: false, default: "{}"
            DateTime :occurred_at, null: false
          end
        end
        Atlas::Runtime::SequelEventStore.new(@db)
      rescue StandardError
        nil
      end

      def default_provider
        return nil if ENV["ATLAS_REX_NO_LLM"] == "1"
        return nil unless defined?(Atlas::Runtime::ProviderFactory)
        return nil unless Atlas::Runtime::ProviderFactory.llm_configured?

        Atlas::Runtime::ProviderFactory.build
      rescue StandardError
        nil
      end
    end
  end
end
