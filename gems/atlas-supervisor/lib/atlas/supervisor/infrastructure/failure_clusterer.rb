# frozen_string_literal: true

module Atlas
  module Supervisor
    # Clusters failure patterns from session spans or benchmark reports.
    class FailureClusterer
      include Atlas::Types::ResultMixin

      Cluster = Data.define(
        :pattern_id,
        :description,
        :frequency,
        :causal_component,
        :evidence_spans
      )

      def initialize(event_store: nil, llm_provider: nil)
        @event_store = event_store
        @llm_provider = llm_provider
        @trace = event_store ? Atlas::Runtime::TraceSession.new(event_store: event_store) : nil
      end

      def call(session_id: nil, bench_failures: nil)
        clusters = []
        clusters.concat(cluster_from_session(session_id)) if session_id && @trace
        clusters.concat(cluster_from_bench(bench_failures)) if bench_failures
        clusters = merge_clusters(clusters)
        clusters = enrich_with_llm(clusters) if llm_enabled? && clusters.any?

        success(clusters: clusters, count: clusters.length)
      end

      private

      def llm_enabled?
        ENV["ATLAS_IMPROVE_LLM"] == "1" && @llm_provider
      end

      def cluster_from_session(session_id)
        result = @trace.call(session_id: session_id)
        return [] unless result.success?

        spans = result.value![:spans]
        clusters = []

        tool_spans = spans.select { |s| s[:kind].to_s == "tool" }
        llm_spans = spans.select { |s| s[:kind].to_s == "llm_round" }
        expected_tools = llm_spans.sum { |s| s[:tool_call_count].to_i }
        actual_tools = tool_spans.length
        if expected_tools.positive? && actual_tools < expected_tools
          deny_rate = (expected_tools - actual_tools).to_f / expected_tools
          clusters << Cluster.new(
            pattern_id: "tool_deny_cluster",
            description: "Tool calls denied or skipped (#{(deny_rate * 100).round(0)}% gap)",
            frequency: expected_tools - actual_tools,
            causal_component: "policy_gate",
            evidence_spans: tool_spans.first(3).map { |s| s[:kind] }
          )
        end

        clusters.concat(cluster_from_session_log(session_id))

        subagent_spans = spans.select { |s| s[:kind].to_s == "subagent" }
        if subagent_spans.length >= 3
          clusters << Cluster.new(
            pattern_id: "subagent_overuse",
            description: "High subagent spawn count (#{subagent_spans.length})",
            frequency: subagent_spans.length,
            causal_component: "org.max_subagent_depth",
            evidence_spans: subagent_spans.first(3).map { |s| s[:role].to_s }
          )
        end

        token_total = llm_spans.sum { |s| s[:tokens_est].to_i }
        if token_total >= 12_000
          clusters << Cluster.new(
            pattern_id: "token_bloat",
            description: "High token usage (#{token_total} est.)",
            frequency: 1,
            causal_component: "packing.slots",
            evidence_spans: ["llm_round"]
          )
        end

        clusters
      end

      def cluster_from_session_log(session_id)
        return [] unless @event_store && defined?(Atlas::Runtime::SessionLogQuery)

        result = Atlas::Runtime::SessionLogQuery.new(event_store: @event_store).call(session_id: session_id)
        return [] unless result.success?

        records = result.value![:records]
        failed = records.select do |r|
          r[:source].to_s.start_with?("tool:") &&
            (r.dig(:payload, :success) == false || r.dig(:payload, "success") == false)
        end
        return [] if failed.empty?

        [
          Cluster.new(
            pattern_id: "session_log_tool_failures",
            description: "Tool failures in session log (#{failed.length})",
            frequency: failed.length,
            causal_component: "tools",
            evidence_spans: failed.first(5).map { |r| r[:source].to_s }
          )
        ]
      rescue StandardError
        []
      end

      def cluster_from_bench(bench_failures)
        return [] unless bench_failures.is_a?(Hash)

        bench_failures.flat_map do |harness, items|
          Array(items).map do |item|
            Cluster.new(
              pattern_id: "bench_fail_#{item['task_id'] || item[:task_id]}",
              description: "Benchmark failure on #{item['task_id'] || item[:task_id]} (success=#{item['success'] || item[:success]})",
              frequency: 1,
              causal_component: "harness.#{harness}",
              evidence_spans: [item["notes"] || item[:notes] || "bench"].compact
            )
          end
        end
      end

      def merge_clusters(clusters)
        merged = Hash.new { |h, k| h[k] = [] }
        clusters.each { |c| merged[c.pattern_id] << c }
        merged.values.map do |group|
          first = group.first
          Cluster.new(
            pattern_id: first.pattern_id,
            description: first.description,
            frequency: group.sum(&:frequency),
            causal_component: first.causal_component,
            evidence_spans: group.flat_map(&:evidence_spans).uniq.first(5)
          )
        end
      end

      def enrich_with_llm(clusters)
        prompt = clusters.map { |c| "- #{c.pattern_id}: #{c.description} (component=#{c.causal_component})" }.join("\n")
        response = @llm_provider.complete(
          messages: [
            { role: "system", content: "Summarize failure clusters in one line each. Return plain text." },
            { role: "user", content: prompt }
          ],
          tools: [],
          model: ENV.fetch("ATLAS_IMPROVE_LLM_MODEL", "openai/gpt-4o-mini"),
          stream: false
        )
        summary = response.respond_to?(:content) ? response.content.to_s : response.to_s
        clusters + [
          Cluster.new(
            pattern_id: "llm_summary",
            description: summary.strip[0, 500],
            frequency: clusters.length,
            causal_component: "advisor.llm",
            evidence_spans: clusters.map(&:pattern_id)
          )
        ]
      rescue StandardError
        clusters
      end
    end
  end
end
