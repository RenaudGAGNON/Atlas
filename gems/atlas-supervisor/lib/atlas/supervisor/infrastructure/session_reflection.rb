# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

module Atlas
  module Supervisor
    # Writes structured post-session reflections (Reflexion pattern).
    class SessionReflection
      include Atlas::Types::ResultMixin

      def initialize(event_store: nil, failure_pipeline: nil, reflections_root: nil)
        @event_store = event_store
        @failure_pipeline = failure_pipeline
        @reflections_root = reflections_root || File.join(Dir.pwd, ".atlas/reflections")
        @trace = event_store ? Atlas::Runtime::TraceSession.new(event_store: event_store) : nil
      end

      def call(session_id:, role: "agent", eval_report: nil)
        spans = load_spans(session_id)
        worked, failed, pattern = analyze(spans, eval_report)
        path = write_reflection(session_id: session_id, role: role, worked: worked, failed: failed, pattern: pattern)
        capture_critical_failure(session_id, failed, eval_report)

        success(path: path, worked: worked, failed: failed, pattern: pattern)
      end

      private

      def load_spans(session_id)
        return [] unless @trace

        result = @trace.call(session_id: session_id)
        result.success? ? result.value![:spans] : []
      end

      def analyze(spans, eval_report)
        tool_count = spans.count { |s| s[:kind].to_s == "tool" }
        llm_rounds = spans.count { |s| s[:kind].to_s == "llm_round" }
        subagents = spans.count { |s| s[:kind].to_s == "subagent" }
        tokens = spans.sum { |s| s[:tokens_est].to_i }

        worked = []
        failed = []
        worked << "Completed #{llm_rounds} LLM rounds with #{tool_count} tool calls" if llm_rounds.positive?
        worked << "Used #{subagents} subagents effectively" if subagents.positive? && subagents <= 2

        if eval_report&.respond_to?(:weighted_total) && eval_report.weighted_total.to_f >= 0.7
          worked << "Eval score #{eval_report.weighted_total} met quality bar"
        end

        failed << "High token usage (#{tokens})" if tokens >= 12_000
        failed << "Many subagents (#{subagents}) — consider depth limit" if subagents >= 3
        if eval_report&.respond_to?(:weighted_total) && eval_report.weighted_total.to_f < 0.5
          failed << "Low eval score #{eval_report.weighted_total}"
        end

        pattern = if failed.any? { |f| f.include?("token") }
                    "Tighten context packing before next similar task"
                  elsif failed.any? { |f| f.include?("subagent") }
                    "Prefer direct tools over subagent delegation for simple lookups"
                  else
                    "Reuse successful tool sequence from this session"
                  end

        [worked, failed, pattern]
      end

      def write_reflection(session_id:, role:, worked:, failed:, pattern:)
        dir = File.join(@reflections_root, role.to_s)
        FileUtils.mkdir_p(dir)
        path = File.join(dir, "#{session_id}.md")
        body = <<~MD
          # Session reflection #{session_id}

          _Generated: #{Time.now.utc.iso8601}_

          ## What worked
          #{bullet_list(worked)}

          ## What failed
          #{bullet_list(failed)}

          ## Pattern to reuse
          #{pattern}
        MD
        File.write(path, body)
        path
      end

      def bullet_list(items)
        list = Array(items).reject(&:empty?)
        return "- (none noted)" if list.empty?

        list.map { |item| "- #{item}" }.join("\n")
      end

      def capture_critical_failure(session_id, failed, eval_report)
        return unless @failure_pipeline
        return if failed.empty?

        @failure_pipeline.capture_failure(
          project_id: "default",
          task_id: session_id,
          attempt_id: SecureRandom.uuid,
          root_cause: failed.first,
          metadata: { eval_score: eval_report&.weighted_total }
        )
      rescue StandardError
        nil
      end
    end
  end
end

require "securerandom"
