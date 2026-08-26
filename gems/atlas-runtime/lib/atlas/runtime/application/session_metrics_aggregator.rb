# frozen_string_literal: true

module Atlas
  module Runtime
    # Aggregates TraceSession spans (+ optional eval/budget) into SessionMetrics.
    class SessionMetricsAggregator
      include Atlas::Types::ResultMixin

      SessionMetrics = Data.define(
        :session_id,
        :counts_by_kind,
        :duration_p50_ms,
        :duration_p95_ms,
        :llm_tokens_est,
        :tool_deny_rate,
        :subagent_count,
        :cost_per_turn_est,
        :eval_score,
        :turn_count,
        :tools_per_round_mean,
        :tools_per_round_p95,
        :tools_per_round_max,
        :multi_tool_rounds
      )

      def initialize(event_store:)
        @event_store = event_store
        @trace = TraceSession.new(event_store: event_store)
      end

      def call(session_id:, eval_report: nil, budget_state: nil)
        result = @trace.call(session_id: session_id)
        return result if result.failure?

        spans = result.value![:spans]
        counts = Hash.new(0)
        durations = []
        llm_tokens = 0
        expected_tools = 0
        tools_per_round = []

        spans.each do |span|
          kind = span[:kind].to_s
          counts[kind] += 1
          durations << span[:duration_ms].to_i if span[:duration_ms]
          llm_tokens += span[:tokens_est].to_i if kind == "llm_round"
          expected_tools += span[:tool_call_count].to_i if kind == "llm_round"
        end

        round_counts = spans.select { |s| s[:kind].to_s == "tool_round" }
                            .map { |s| s[:tool_call_count].to_i }
                            .select(&:positive?)
        tools_per_round = if round_counts.any?
                            round_counts
                          else
                            spans.select { |s| s[:kind].to_s == "llm_round" }
                                 .map { |s| s[:tool_call_count].to_i }
                                 .select(&:positive?)
                          end

        tool_total = [counts["tool"], expected_tools].max
        tool_denies = [expected_tools - counts["tool"], 0].max

        turn_count = [counts["turn"], counts["agent"], 1].max
        eval_score = extract_eval_score(eval_report)
        budget_tokens = extract_budget_tokens(budget_state)
        tokens = llm_tokens.positive? ? llm_tokens : budget_tokens

        success(
          SessionMetrics.new(
            session_id: session_id,
            counts_by_kind: counts,
            duration_p50_ms: percentile(durations, 0.5),
            duration_p95_ms: percentile(durations, 0.95),
            llm_tokens_est: tokens,
            tool_deny_rate: tool_total.zero? ? 0.0 : (tool_denies.to_f / tool_total),
            subagent_count: counts["subagent"],
            cost_per_turn_est: (tokens.to_f / turn_count).round(2),
            eval_score: eval_score,
            turn_count: turn_count,
            tools_per_round_mean: mean(tools_per_round),
            tools_per_round_p95: percentile(tools_per_round, 0.95).to_f,
            tools_per_round_max: tools_per_round.max.to_i,
            multi_tool_rounds: tools_per_round.count { |n| n >= 2 }
          )
        )
      end

      private

      def extract_eval_score(report)
        return nil if report.nil?
        return report.weighted_total if report.respond_to?(:weighted_total)
        return report[:weighted_total] if report.is_a?(Hash)

        nil
      end

      def extract_budget_tokens(state)
        return 0 if state.nil?
        return state.consumed if state.respond_to?(:consumed)
        return state[:tokens].to_i if state.is_a?(Hash)

        0
      end

      def mean(values)
        return 0.0 if values.empty?

        (values.sum.to_f / values.length).round(2)
      end

      def percentile(values, pct)
        return 0 if values.empty?

        sorted = values.sort
        idx = ((sorted.length - 1) * pct).round
        sorted[idx]
      end
    end
  end
end
