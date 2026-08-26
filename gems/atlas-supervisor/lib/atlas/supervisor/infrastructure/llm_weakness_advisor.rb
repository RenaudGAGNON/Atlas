# frozen_string_literal: true

module Atlas
  module Supervisor
    # Maps FailureClusterer output → improvement proposal hashes.
    class LlmWeaknessAdvisor
      CLUSTER_KIND_MAP = {
        "tool_deny_cluster" => "info.high_tool_deny_rate",
        "subagent_overuse" => "org.reduce_subagent_depth",
        "token_bloat" => "packing.tighten_volatile"
      }.freeze

      def build_proposals(clusters: [])
        Array(clusters).flat_map do |cluster|
          kind = CLUSTER_KIND_MAP[cluster.pattern_id]
          next unless kind

          [{
            kind: kind,
            rationale: "[cluster #{cluster.pattern_id}] #{cluster.description}",
            payload: cluster_payload(kind, cluster)
          }]
        end.compact
      end

      private

      def cluster_payload(kind, cluster)
        case kind
        when "packing.tighten_volatile"
          {
            slots: {
              tool_results: { budget: 4_000, policy: "summarize" },
              relevant_files: { budget: 4_000, policy: "drop" },
              project_memory: { budget: 1_500, policy: "summarize" }
            },
            cluster_id: cluster.pattern_id
          }
        when "org.reduce_subagent_depth"
          { max_subagent_depth: 1, cluster_id: cluster.pattern_id }
        when "info.high_tool_deny_rate"
          { informational: true, cluster_id: cluster.pattern_id, component: cluster.causal_component }
        else
          { cluster_id: cluster.pattern_id }
        end
      end
    end
  end
end
