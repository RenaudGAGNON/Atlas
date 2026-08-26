# frozen_string_literal: true

require "json"

module AtlasAgentHarness
  # Import official SWE-bench harness reports (+ optional predictions JSONL).
  # https://github.com/SWE-bench/SWE-bench
  class SwebenchImport
    def initialize(report_path:, predictions_path: nil)
      @report = JSON.parse(File.read(report_path))
      @predictions = predictions_path ? load_predictions(predictions_path) : {}
    end

    def model
      @report["model_name_or_path"] ||
        @report["model"] ||
        @predictions.values.first&.dig("model_name_or_path") ||
        "unknown"
    end

    def resolved_ids
      Array(@report["resolved_ids"] || @report["resolved"]).map(&:to_s)
    end

    def all_ids
      ids = Array(@report["submitted_ids"] || @report["completed_ids"] || @report["instance_ids"])
      if ids.empty?
        total = @report["total_instances"] || @report["submitted_instances"]
        ids = resolved_ids.dup
        ids.concat(Array(@report["unresolved_ids"]))
        ids.concat(Array(@report["error_ids"]))
        ids.uniq!
        ids = (1..total.to_i).map(&:to_s) if ids.empty? && total
      end
      ids.map(&:to_s).uniq
    end

    def resolved_rate
      if @report["resolved_instances"] && (@report["submitted_instances"] || @report["total_instances"])
        den = (@report["submitted_instances"] || @report["total_instances"]).to_f
        return 0.0 if den.zero?

        return @report["resolved_instances"].to_f / den
      end

      den = all_ids.size
      return 0.0 if den.zero?

      resolved_ids.size.to_f / den
    end

    def each_result(run_id:, harness: "other", fixture: false)
      all_ids.map do |iid|
        resolved = resolved_ids.include?(iid)
        pred = @predictions[iid] || {}
        patch = pred["model_patch"] || pred["patch"] || ""
        AtlasAgentHarness::ResultWriter.payload(
          suite_id: "swebench",
          task_id: "swebench:#{iid}",
          harness: harness,
          model: pred["model_name_or_path"] || model,
          run_id: run_id,
          source: "swebench",
          fixture: fixture,
          metrics: {
            "task_success" => resolved ? 1.0 : 0.0,
            "llm_tokens" => pred["tokens"].to_i,
            "llm_rounds" => pred["rounds"].to_i,
            "wall_time_s" => pred["wall_time_s"].to_f,
            "tool_calls" => pred["tool_calls"].to_i,
            "artifact_quality" => resolved ? 10.0 : 0.0,
            "test_pass_rate" => resolved ? 1.0 : 0.0
          },
          artifacts: patch.empty? ? [] : [{ path: "#{iid}.patch", bytes: patch.bytesize }],
          checks: [{ kind: "swebench_resolved", ok: resolved, detail: iid }],
          notes: fixture ? "fixture #{resolved ? 'resolved' : 'unresolved'}" : (resolved ? "resolved" : "unresolved"),
          external: {
            "bench" => "swebench",
            "instance_id" => iid,
            "resolved" => resolved,
            "fixture" => fixture
          }
        )
      end
    end

    def summary_result(run_id:, harness: "other", fixture: false)
      rate = resolved_rate
      n = [@report["submitted_instances"] || all_ids.size, 1].max
      pred_tokens = all_ids.sum { |iid| (@predictions[iid] || {})["tokens"].to_i }
      pred_rounds = all_ids.sum { |iid| (@predictions[iid] || {})["rounds"].to_i }
      pred_tools = all_ids.sum { |iid| (@predictions[iid] || {})["tool_calls"].to_i }
      pred_wall = all_ids.sum { |iid| (@predictions[iid] || {})["wall_time_s"].to_f }
      AtlasAgentHarness::ResultWriter.payload(
        suite_id: "swebench",
        task_id: "swebench:aggregate",
        harness: harness,
        model: model,
        run_id: run_id,
        source: "swebench",
        fixture: fixture,
        metrics: {
          "task_success" => rate.round(4),
          "llm_tokens" => pred_tokens,
          "llm_rounds" => pred_rounds,
          "wall_time_s" => pred_wall.round(3),
          "tool_calls" => pred_tools,
          "artifact_quality" => (rate * 10).round(2),
          "test_pass_rate" => rate.round(4)
        },
        checks: [{
          kind: "swebench_resolved_rate",
          ok: rate.positive?,
          detail: "resolved=#{resolved_ids.size}/#{n}"
        }],
        notes: fixture ? "fixture SWE-bench resolved_rate=#{rate.round(4)}" : "SWE-bench report resolved_rate=#{rate.round(4)}",
        external: {
          "bench" => "swebench",
          "n" => n,
          "resolved" => resolved_ids.size,
          "resolved_rate" => rate.round(4),
          "fixture" => fixture
        }
      )
    end

    private

    def load_predictions(path)
      rows = {}
      File.foreach(path) do |line|
        next if line.strip.empty?

        obj = JSON.parse(line)
        id = obj["instance_id"] || obj["id"]
        rows[id.to_s] = obj if id
      end
      rows
    rescue JSON::ParserError
      data = JSON.parse(File.read(path))
      Array(data).each_with_object({}) do |obj, acc|
        id = obj["instance_id"] || obj["id"]
        acc[id.to_s] = obj if id
      end
    end
  end
end
