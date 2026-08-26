# frozen_string_literal: true

module Atlas
  module Supervisor
    # Bridge for obs.* workflow handlers → metrics + advisor (tools soft-calls this).
    module ObservabilityBridge
      module_function

      def aggregate(ctx)
        run = ctx.workflow_run
        session_id = run.inputs["session_id"] || run.inputs[:session_id] || run.workflow_id.to_s
        store = Thread.current[:atlas_event_store]
        db = Thread.current[:atlas_improve_db]

        payload = {
          "session_id" => session_id,
          "total_tokens" => 0,
          "cost_usd" => 0.0
        }

        if store && defined?(Atlas::Runtime::SessionMetricsAggregator)
          eval_report = SessionEvalLoader.load(session_id: session_id)
          failure_candidates = eval_report.respond_to?(:failure_candidates) ? eval_report.failure_candidates : []
          metrics_result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: store).call(
            session_id: session_id,
            eval_report: eval_report
          )
          if metrics_result.success?
            metrics = metrics_result.value!
            payload = {
              "session_id" => session_id,
              "total_tokens" => metrics.llm_tokens_est,
              "cost_usd" => (metrics.llm_tokens_est * 0.000002).round(6),
              "cost_per_turn_est" => metrics.cost_per_turn_est,
              "counts_by_kind" => metrics.counts_by_kind,
              "subagent_count" => metrics.subagent_count,
              "eval_score" => metrics.eval_score
            }

            if db
              proposals = ImprovementProposalStore.new(db)
              advisor = CompositeImprovementAdvisor.new(
                store: proposals,
                event_store: store,
                llm_provider: llm_provider_if_enabled
              )
              advice = advisor.call(
                metrics: metrics,
                eval_report: eval_report,
                failure_candidates: failure_candidates
              )
              payload["proposals"] = advice.value![:proposals] if advice.success?
              payload["clusters"] = advice.value![:clusters] if advice.success?
              run.write_blackboard(section: "obs", key: "proposals", value: payload["proposals"])
            end
          end
        end

        run.write_blackboard(section: "obs", key: "costs", value: payload)
        payload
      end

      def llm_provider_if_enabled
        return nil unless ENV["ATLAS_IMPROVE_LLM"] == "1"
        return nil unless defined?(Atlas::Runtime::ProviderFactory) && Atlas::Runtime::ProviderFactory.llm_configured?

        Atlas::Runtime::ProviderFactory.build
      rescue StandardError
        nil
      end
      private_class_method :llm_provider_if_enabled
    end
  end
end
