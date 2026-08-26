# frozen_string_literal: true

require "json"
require "time"

module AtlasAgentHarness
  # Import τ²-bench (tau2) `results.json` into the shared result schema.
  # Official CLI: https://github.com/sierra-research/tau2-bench
  class Tau2Import
    def initialize(path)
      @raw = JSON.parse(File.read(path))
    end

    def model
      info = @raw["info"] || @raw["config"] || {}
      info["agent_llm"] || info["agent"] || info.dig("agent", "llm") || "unknown"
    end

    def domain
      info = @raw["info"] || @raw["config"] || {}
      info["domain"] || info["env"] || "unknown"
    end

    def simulations
      sims = @raw["simulations"] || @raw["results"] || @raw["trajs"]
      sims = [@raw] if sims.nil? && (@raw["task_id"] || @raw["reward"])
      Array(sims)
    end

    def each_result(run_id:, harness: "other", fixture: false)
      simulations.map do |sim|
        task_id = sim["task_id"] || sim["id"] || sim.dig("task", "id") || "unknown"
        reward = extract_reward(sim)
        messages = Array(sim["messages"] || sim["traj"] || sim["trajectory"])
        tool_calls = count_tools(messages) + sim["tool_calls"].to_i
        rounds = count_rounds(messages, sim)
        tokens = extract_tokens(sim)
        duration = (sim["duration"] || sim["duration_s"] || sim["wall_time"] || 0).to_f

        AtlasAgentHarness::ResultWriter.payload(
          suite_id: "tau2",
          task_id: "tau2:#{domain}:#{task_id}",
          harness: harness,
          model: sim["agent_llm"] || model,
          run_id: run_id,
          session_id: sim["id"],
          started_at: sim["timestamp"] || Time.now.utc,
          finished_at: Time.now.utc,
          source: "tau2",
          fixture: fixture,
          metrics: {
            "task_success" => reward,
            "llm_tokens" => tokens,
            "llm_rounds" => rounds,
            "wall_time_s" => duration,
            "tool_calls" => tool_calls,
            "artifact_quality" => (reward * 10).round(2),
            "test_pass_rate" => reward,
            "reward" => reward
          },
          checks: [{ kind: "tau2_reward", ok: reward >= 1.0, detail: "reward=#{reward}" }],
          notes: fixture ? "fixture import from tau2 #{domain}" : "imported from tau2 #{domain}",
          external: {
            "bench" => "tau2",
            "domain" => domain,
            "task_id" => task_id,
            "trial" => sim["trial"] || sim["trial_idx"],
            "pass_at_1" => reward,
            "fixture" => fixture
          }
        )
      end
    end

    def summary_result(run_id:, harness: "other", fixture: false)
      rows = each_result(run_id: run_id, harness: harness, fixture: fixture)
      return rows.first if rows.size <= 1

      n = rows.size
      success = rows.sum { |r| r[:metrics]["task_success"].to_f } / n
      AtlasAgentHarness::ResultWriter.payload(
        suite_id: "tau2",
        task_id: "tau2:#{domain}:aggregate",
        harness: harness,
        model: model,
        run_id: run_id,
        source: "tau2",
        fixture: fixture,
        metrics: {
          "task_success" => success.round(4),
          "llm_tokens" => rows.sum { |r| r[:metrics]["llm_tokens"].to_i },
          "llm_rounds" => rows.sum { |r| r[:metrics]["llm_rounds"].to_i },
          "wall_time_s" => rows.sum { |r| r[:metrics]["wall_time_s"].to_f }.round(3),
          "tool_calls" => rows.sum { |r| r[:metrics]["tool_calls"].to_i },
          "artifact_quality" => (success * 10).round(2),
          "test_pass_rate" => success.round(4)
        },
        checks: [{ kind: "tau2_pass1", ok: success.positive?, detail: "n=#{n} mean=#{success.round(3)}" }],
        notes: fixture ? "fixture aggregate of #{n} tau2 simulations (#{domain})" : "aggregate of #{n} tau2 simulations (#{domain})",
        external: { "bench" => "tau2", "domain" => domain, "n" => n, "pass_at_1" => success.round(4), "fixture" => fixture }
      )
    end
    private

    def extract_reward(sim)
      r = sim["reward"] || sim.dig("reward_info", "reward") || sim["score"]
      r.nil? ? 0.0 : r.to_f
    end

    def extract_tokens(sim)
      usage = sim["usage"] || sim["agent_cost"] || sim["cost"] || {}
      if usage.is_a?(Hash)
        (usage["total_tokens"] || usage["prompt_tokens"].to_i + usage["completion_tokens"].to_i).to_i
      else
        sim["tokens"].to_i
      end
    end

    # Count tool *requests* only. Do not include role=="tool" responses —
    # those pair 1:1 with requests and would ~2× inflate the metric.
    def count_tools(messages)
      messages.sum do |m|
        role = (m["role"] || m[:role]).to_s
        next 0 if role == "tool"

        if m["tool_calls"]
          Array(m["tool_calls"]).size
        elsif m["function_call"] || m["tool_call"]
          1
        else
          0
        end
      end
    end

    def count_rounds(messages, sim)
      n = sim["num_turns"] || sim["turns"]
      return n.to_i if n

      messages.count { |m| %w[assistant agent].include?((m["role"] || m[:role]).to_s) }
    end
  end
end
