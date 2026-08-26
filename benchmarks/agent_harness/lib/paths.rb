# frozen_string_literal: true

require "fileutils"

module AtlasAgentHarness
  # Fixed layout under benchmarks/agent_harness/
  module Paths
    ROOT = File.expand_path("..", __dir__)
    RESULTS = File.join(ROOT, "results")
    IMPORTS = File.join(ROOT, "imports")
    HERMES = File.join(IMPORTS, "hermes")
    # Shared / legacy single-file imports (not fair for Atlas vs Hermes live compare)
    TAU2_RESULTS = File.join(IMPORTS, "tau2", "results.json")
    TAU2_ROOT = File.join(IMPORTS, "tau2", "repo")
    SWE_REPORT = File.join(IMPORTS, "swebench", "report.json")
    SWE_PREDICTIONS = File.join(IMPORTS, "swebench", "predictions.jsonl")

    module_function

    def ensure!
      FileUtils.mkdir_p(RESULTS)
      FileUtils.mkdir_p(HERMES)
      %w[atlas hermes].each do |h|
        FileUtils.mkdir_p(File.join(IMPORTS, "tau2", h))
        FileUtils.mkdir_p(File.join(IMPORTS, "swebench", h))
      end
      FileUtils.mkdir_p(File.dirname(TAU2_RESULTS))
      FileUtils.mkdir_p(File.dirname(SWE_REPORT))
    end

    # Per-run subdirectory for temporary result JSON (+ report when protocol).
    # Override with ATLAS_BENCH_RESULTS_DIR (e.g. protocol packs all seeds in one folder).
    def results_dir_for(run_id)
      explicit = ENV["ATLAS_BENCH_RESULTS_DIR"].to_s.strip
      return explicit unless explicit.empty?

      dir = File.join(RESULTS, run_id.to_s)
      FileUtils.mkdir_p(dir)
      dir
    end

    def find_result_files(dir = RESULTS, run_id: nil)
      pattern = File.join(dir, "**", "*.json")
      Dir.glob(pattern).reject do |f|
        base = File.basename(f)
        base == ".gitkeep" || base.end_with?("_report.json") || base == "report.json"
      end.select do |f|
        run_id.nil? || File.basename(f).include?(run_id) || File.basename(File.dirname(f)).include?(run_id)
      end
    end

    def report_json_path(results_dir, protocol_id)
      File.join(results_dir, "#{protocol_id}_report.json")
    end

    def report_md_path(results_dir, protocol_id)
      File.join(results_dir, "#{protocol_id}_report.md")
    end

    def tau2_results_for(harness)
      File.join(IMPORTS, "tau2", harness.to_s, "results.json")
    end

    def swe_report_for(harness)
      File.join(IMPORTS, "swebench", harness.to_s, "report.json")
    end

    def swe_predictions_for(harness)
      File.join(IMPORTS, "swebench", harness.to_s, "predictions.jsonl")
    end
  end
end
