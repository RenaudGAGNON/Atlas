# frozen_string_literal: true

module AtlasAgentHarness
  module Scoring
    module_function

    WAVE_DELTA = 0.03
    EXCLUDED_SHARED_TASKS = %w[atlas_workflow_code_issue tau2_coupled swebench_coupled].freeze

    def composite(metrics, ignore_missing_tokens: false)
      m = metrics || {}
      tokens = m["llm_tokens"].to_i
      rounds = m["llm_rounds"].to_i
      # When one harness lacks token/round telemetry, compare on success/quality/wall only.
      token_penalty = ignore_missing_tokens ? 0.0 : (Math.log([tokens, 1].max) * 0.15)
      round_penalty = ignore_missing_tokens ? 0.0 : (rounds.to_f * 0.05)
      (m["task_success"].to_f * 5) +
        m["artifact_quality"].to_f -
        token_penalty -
        round_penalty -
        (m["wall_time_s"].to_f * 0.01)
    end

    # Higher is better: success density vs token spend (tokens may be 0 for Hermes).
    def efficiency(metrics)
      m = metrics || {}
      success = m["task_success"].to_f
      tokens = [m["llm_tokens"].to_i, 0].max
      wall = [m["wall_time_s"].to_f, 0.001].max
      if tokens.positive?
        (success / Math.log(tokens + Math::E)).round(4)
      else
        (success / Math.log(wall + Math::E)).round(4)
      end
    end

    def shared_row?(row)
      id = row["task_id"].to_s
      EXCLUDED_SHARED_TASKS.none? { |t| id.include?(t) }
    end

    # Exclude self-check / fixture placeholders from scoring (live agent rows only).
    def scored_row?(row)
      return false unless shared_row?(row)
      return false if row["run_id"].to_s.include?("-check")
      return false if truthy?(row["fixture"])
      return false if row["notes"].to_s.match?(/\bfixture\b/i)

      true
    end

    def truthy?(value)
      value == true || value.to_s == "true" || value.to_s == "1"
    end
    module_function :truthy?
    def wave_for(row)
      case row["source"].to_s
      when "tau2" then "B"
      when "swebench" then "C"
      else "A"
      end
    end

    def wave_winner(means, composites: nil, delta: WAVE_DELTA)
      return "n/a" if means.empty?
      return "#{means.keys.first}_only" if means.size == 1

      ranked = means.sort_by { |_, v| -v }
      best_name, best = ranked.first
      _second_name, second = ranked[1]
      return best_name if (best - second).abs >= delta

      # Tie on success → departage on composite (quality − tokens/rounds/wall).
      if composites.is_a?(Hash) && composites.size >= 2
        c_ranked = composites.sort_by { |_, v| -v }
        c_best, c_val = c_ranked.first
        _, c_second = c_ranked[1]
        return (c_val - c_second).abs < 0.05 ? "tie" : c_best
      end

      "tie"
    end
  end
end
