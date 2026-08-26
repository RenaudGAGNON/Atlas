# frozen_string_literal: true

require "json"
require "fileutils"
require_relative "scoring"

module AtlasAgentHarness
  # Bridge benchmark results ↔ Atlas improvement proposals (Propose-Evaluate-Accept).
  class ImprovementBridge
    VALIDATION_TASKS = %w[skill_invent_reuse code_nav_pinpoint context_file_follow debug_failing_spec].freeze

    KIND_PROJECTIONS = {
      "packing.tighten_volatile" => { "llm_tokens" => -0.15, "task_success" => 0.0, "artifact_quality" => 0.0 },
      "router.downshift" => { "llm_tokens" => -0.10, "task_success" => -0.02, "artifact_quality" => -0.05 },
      "org.reduce_subagent_depth" => { "llm_tokens" => -0.08, "task_success" => 0.0, "artifact_quality" => 0.0 },
      "workflow.raise_early_stop" => { "llm_tokens" => -0.05, "task_success" => -0.01, "artifact_quality" => 0.0 },
      "memory.promote_failure" => { "llm_tokens" => -0.03, "task_success" => 0.02, "artifact_quality" => 0.05 },
      "tool.promote" => { "llm_tokens" => -0.05, "task_success" => 0.03, "artifact_quality" => 0.08 },
      "plugin.enable" => { "llm_tokens" => -0.02, "task_success" => 0.02, "artifact_quality" => 0.05 }
    }.freeze

    def initialize(baseline_path: nil, results_dir: nil)
      @baseline_path = baseline_path || default_baseline_path
      @results_dir = results_dir || File.join(__dir__, "..", "results")
    end

    def load_baseline
      return default_baseline unless File.file?(@baseline_path)

      JSON.parse(File.read(@baseline_path))
    rescue JSON::ParserError
      default_baseline
    end

    def load_bench_failures(run_id:)
      candidates = [
        File.join(@results_dir, run_id.to_s, "#{run_id}_report.json"),
        File.join(@results_dir, "#{run_id}_report.json")
      ]
      report_path = candidates.find { |p| File.file?(p) }
      return {} unless report_path

      data = JSON.parse(File.read(report_path))
      data["failures"] || {}
    rescue JSON::ParserError
      {}
    end

    def validate_proposal(proposal:, baseline: nil)
      baseline ||= load_baseline
      kind = proposal[:kind] || proposal["kind"]
      projection = KIND_PROJECTIONS[kind.to_s] || {}

      before = aggregate_metrics(baseline)
      after = project_metrics(before, projection)

      delta = {
        "task_success_delta" => after["task_success"] - before["task_success"],
        "tokens_delta_pct" => pct_delta(before["llm_tokens"], after["llm_tokens"]),
        "quality_delta" => after["artifact_quality"] - before["artifact_quality"],
        "composite_before" => Scoring.composite(before),
        "composite_after" => Scoring.composite(after)
      }

      accepted = delta["task_success_delta"] >= -0.01 &&
                 !(delta["tokens_delta_pct"] > 0.20 && delta["quality_delta"] <= 0.0)

      {
        "accepted" => accepted,
        "baseline" => before,
        "projected" => after,
        "delta" => delta,
        "kind" => kind.to_s,
        "validation_tasks" => VALIDATION_TASKS,
        "mode" => "projected"
      }
    end

    private

    def default_baseline_path
      File.join(__dir__, "..", "baseline", "scorecard.json")
    end

    def default_baseline
      {
        "protocol_id" => "baseline",
        "by_source" => [
          {
            "harness" => "atlas",
            "mean_success" => 0.869,
            "mean_tokens" => 56_785.0,
            "mean_quality" => 7.78,
            "mean_composite" => 9.86
          }
        ]
      }
    end

    def aggregate_metrics(baseline)
      row = Array(baseline["by_source"]).find { |r| r["harness"] == "atlas" } ||
            Array(baseline["by_source"]).first ||
            {}
      {
        "task_success" => row["mean_success"].to_f,
        "llm_tokens" => row["mean_tokens"].to_f,
        "artifact_quality" => row["mean_quality"].to_f,
        "llm_rounds" => row["mean_rounds"].to_f,
        "wall_time_s" => row["mean_wall_s"].to_f
      }
    end

    def project_metrics(base, projection)
      projected = base.dup
      projection.each do |key, factor|
        current = projected[key].to_f
        projected[key] = if key == "llm_tokens"
                           current * (1.0 + factor)
                         else
                           [(current + factor), 0.0].max
                         end
      end
      projected
    end

    def pct_delta(before, after)
      return 0.0 if before.to_f.zero?

      ((after.to_f - before.to_f) / before.to_f).round(4)
    end
  end
end
