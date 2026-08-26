# frozen_string_literal: true

module AtlasAgentHarness
  # Shared multi-phase task loop for Atlas / Hermes runners.
  module PhaseRunner
    module_function

    CORE_TOOLS = %w[read_file write_file patch_file grep shell].freeze
    EXTRA_TOOLS = {
      "memory" => "memory",
      "skill" => "skill",
      "todo" => "todo"
    }.freeze

    def tool_names_for(task)
      listed = Array(task["tools"]).map(&:to_s)
      return CORE_TOOLS if listed.empty?

      (CORE_TOOLS | listed.map { |t| EXTRA_TOOLS[t] || t }).uniq
    end

    def hermes_toolsets_for(task)
      base = ENV.fetch("ATLAS_BENCH_HERMES_TOOLSETS", "terminal").split(",").map(&:strip)
      listed = Array(task["tools"]).map(&:to_s)
      base << "memory" if listed.include?("memory")
      base << "skills" if listed.include?("skill") || listed.include?("skill_manage")
      base << "delegation" if listed.include?("delegate") || listed.include?("invoke_subagent") ||
                             task["category"].to_s == "delegation"
      base << "mcp" if listed.include?("mcp") || task["mcp"]
      base.uniq.join(",")
    end

    def hermes_max_turns(task, phase_expect: nil)
      budget = phase_expect&.dig("budget") || task.dig("expect", "budget") || {}
      budget["max_rounds"]&.to_i
    end

    def hermes_skills_flag(_task)
      # Workdir skills live under ./skills — do not pass -s <name>.
      # Hermes -s looks up ~/.hermes/skills and fails with "Unknown skill(s)"
      # (0 tokens, 0 rounds) before the agent starts.
      nil
    end

    def aggregate_metrics(parts)
      {
        "task_success" => 0.0,
        "llm_tokens" => parts.sum { |m| m["llm_tokens"].to_i },
        "llm_tokens_in" => sum_optional(parts, "llm_tokens_in"),
        "llm_tokens_out" => sum_optional(parts, "llm_tokens_out"),
        "llm_tokens_cache" => sum_optional(parts, "llm_tokens_cache"),
        "llm_rounds" => parts.sum { |m| m["llm_rounds"].to_i },
        "wall_time_s" => parts.sum { |m| m["wall_time_s"].to_f }.round(3),
        "tool_calls" => parts.sum { |m| m["tool_calls"].to_i },
        "policy_deny_rate" => mean_optional(parts, "policy_deny_rate"),
        "subagent_spawn_count" => parts.sum { |m| m["subagent_spawn_count"].to_i },
        "memory_recall_hits" => parts.sum { |m| m["memory_recall_hits"].to_i }
      }.compact
    end

    def sum_optional(parts, key)
      vals = parts.filter_map { |m| m[key] }
      return nil if vals.empty?

      vals.sum(&:to_i)
    end

    def mean_optional(parts, key)
      vals = parts.filter_map { |m| m[key] }
      return nil if vals.empty?

      vals.sum(&:to_f) / vals.size
    end

    def merge_evaluation(parts, phase_metrics: [], compare_phases: false)
      checks = parts.flat_map { |p| Array(p[:checks]) }
      if compare_phases && phase_metrics.size >= 2
        checks.concat(phase_efficiency_checks(phase_metrics))
      end
      success = checks.empty? ? 0.0 : checks.count { |c| c[:ok] || c["ok"] }.to_f / checks.size
      judges = parts.filter_map { |p| p[:judge] }
      judge = judges.last
      artifacts = parts.flat_map { |p| Array(p[:artifacts]) }.uniq { |a| a[:path] || a["path"] }
      {
        checks: checks,
        task_success: success,
        judge: judge,
        artifacts: artifacts
      }
    end

    def phase_efficiency_checks(phase_metrics)
      discover = phase_metrics[0] || {}
      reuse = phase_metrics[1] || {}
      r0 = discover["llm_rounds"].to_i
      r1 = reuse["llm_rounds"].to_i
      t0 = discover["llm_tokens"].to_i
      t1 = reuse["llm_tokens"].to_i
      checks = []
      if r0.positive? && r1.positive?
        checks << {
          kind: "reuse_rounds_lte",
          ok: r1 <= r0,
          detail: "reuse=#{r1} discover=#{r0}"
        }
      end
      if t0.positive? && t1.positive?
        checks << {
          kind: "reuse_tokens_lte",
          ok: t1 <= t0,
          detail: "reuse=#{t1} discover=#{t0}"
        }
      end
      checks
    end
  end
end
