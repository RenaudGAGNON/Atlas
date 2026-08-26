# frozen_string_literal: true

module Atlas
  module Supervisor
    # Deterministic rules → ImprovementProposal kinds (no LLM).
    class ImprovementAdvisor
      include Atlas::Types::ResultMixin

      ALLOWED_KINDS = %w[
        router.downshift
        packing.tighten_volatile
        org.reduce_subagent_depth
        workflow.raise_early_stop
        memory.promote_failure
        tool.promote
        plugin.enable
        info.high_tool_deny_rate
      ].freeze

      DEFAULTS = {
        cost_per_turn_threshold: 8_000,
        min_eval_for_downshift: 0.7,
        subagent_count_threshold: 3,
        tool_deny_rate_threshold: 0.3,
        tokens_for_packing: 12_000
      }.freeze

      def initialize(store:, thresholds: {})
        @store = store
        @thresholds = DEFAULTS.merge(thresholds)
      end

      def call(metrics:, eval_report: nil, failure_candidates: [])
        proposals = build_proposals(
          metrics: metrics,
          eval_report: eval_report,
          failure_candidates: failure_candidates
        )

        persisted = proposals.map do |proposal|
          @store.create!(
            session_id: metrics.session_id,
            kind: proposal[:kind],
            rationale: proposal[:rationale],
            payload: proposal[:payload]
          )
        end
        success(proposals: persisted, count: persisted.length)
      end

      def build_proposals(metrics:, eval_report: nil, failure_candidates: [])
        proposals = []
        proposals.concat(rule_router_downshift(metrics))
        proposals.concat(rule_packing(metrics))
        proposals.concat(rule_subagent_depth(metrics))
        proposals.concat(rule_early_stop(metrics))
        proposals.concat(rule_tool_deny(metrics))
        proposals.concat(rule_promote_failures(metrics, failure_candidates, eval_report))
        proposals
      end

      private

      def rule_router_downshift(metrics)
        score = metrics.eval_score
        return [] if score && score < @thresholds[:min_eval_for_downshift]
        return [] if metrics.cost_per_turn_est < @thresholds[:cost_per_turn_threshold]

        [{
          kind: "router.downshift",
          rationale: "cost_per_turn_est=#{metrics.cost_per_turn_est} above #{@thresholds[:cost_per_turn_threshold]} with acceptable quality",
          payload: { default_model: "openai/gpt-4o-mini", target: "router.default_model" }
        }]
      end

      def rule_packing(metrics)
        return [] if metrics.llm_tokens_est < @thresholds[:tokens_for_packing]

        [{
          kind: "packing.tighten_volatile",
          rationale: "llm_tokens_est=#{metrics.llm_tokens_est} — tighten volatile slot budgets",
          payload: {
            slots: {
              tool_results: { budget: 4_000, policy: "summarize" },
              relevant_files: { budget: 4_000, policy: "drop" },
              project_memory: { budget: 1_500, policy: "summarize" }
            }
          }
        }]
      end

      def rule_subagent_depth(metrics)
        return [] if metrics.subagent_count < @thresholds[:subagent_count_threshold]
        return [] if metrics.eval_score && metrics.eval_score >= 0.85

        [{
          kind: "org.reduce_subagent_depth",
          rationale: "subagent_count=#{metrics.subagent_count} with limited eval gain",
          payload: { max_subagent_depth: 1 }
        }]
      end

      def rule_early_stop(metrics)
        orch = metrics.counts_by_kind["orchestration"].to_i
        return [] if orch < 4
        return [] if metrics.eval_score.nil? || metrics.eval_score >= 0.6

        [{
          kind: "workflow.raise_early_stop",
          rationale: "orchestration steps=#{orch} with low eval_score=#{metrics.eval_score}",
          payload: { early_stop_min_score: 0.55 }
        }]
      end

      def rule_tool_deny(metrics)
        return [] if metrics.tool_deny_rate < @thresholds[:tool_deny_rate_threshold]

        [{
          kind: "info.high_tool_deny_rate",
          rationale: "tool_deny_rate=#{metrics.tool_deny_rate.round(2)} — review policy (no auto edit)",
          payload: { informational: true }
        }]
      end

      def rule_promote_failures(metrics, failure_candidates, eval_report)
        candidates = Array(failure_candidates)
        if candidates.empty? && eval_report.respond_to?(:failure_candidates)
          candidates = Array(eval_report.failure_candidates)
        end
        return [] if candidates.empty?

        candidates.first(3).map do |candidate|
          {
            kind: "memory.promote_failure",
            rationale: "eval failure candidate for procedural promotion",
            payload: { failure: candidate }
          }
        end
      end
    end
  end
end
