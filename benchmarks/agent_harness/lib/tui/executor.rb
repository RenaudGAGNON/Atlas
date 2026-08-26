# frozen_string_literal: true

require "open3"
require "time"

require_relative "../paths"
require_relative "../protocol_runner"

module AtlasAgentHarness
  module Tui
    # Runs benchmark commands from TUI configuration (stdout → log callback).
    class Executor
      def initialize(log:)
        @log = log
        @repo = File.expand_path("../../..", Paths::ROOT)
      end

      def call(config)
        apply_tau2_root!(config)
        case config.mode
        when "local_atlas"
          run_local_harness!(config, "atlas")
        when "local_hermes"
          run_local_harness!(config, "hermes")
        when "local_both"
          run_local_harness!(config, "atlas")
          run_local_harness!(config, "hermes")
        when "protocol"
          run_protocol!(config)
        when "unified"
          run_unified!(config)
        else
          @log.call("unknown mode #{config.mode}")
          1
        end
      rescue StandardError => e
        @log.call("ERROR #{e.class}: #{e.message}")
        1
      end

      private

      def run_local_harness!(config, harness)
        script = harness == "hermes" ? "run_hermes.rb" : "run_atlas.rb"
        exit_codes = []

        (1..config.seeds).each do |i|
          sid = config.seed_run_id(i)
          @log.call("── seed #{i}/#{config.seeds} run_id=#{sid} harness=#{harness} ──")
          code = sh!(script, env: bench_env(config, sid))
          exit_codes << code
        end

        compare!(config) if config.compare
        exit_codes.max || 0
      end

      def run_protocol!(config)
        runner = ProtocolRunner.new(
          model: config.model,
          seeds: config.seeds,
          tasks: config.enabled_task_ids,
          waves: config.waves,
          run_atlas: config.run_atlas,
          run_hermes: config.run_hermes,
          protocol_id: config.run_id,
          log: @log
        )
        result = runner.call
        compare!(config, results_dir: File.dirname(result[:md_path])) if config.compare
        waves = result.dig(:report, "waves_run") || []
        waves.any? { |w| w["status"] == "fail" } ? 1 : 0
      end

      def run_unified!(config)
        args = [
          "bundle", "exec", "ruby", File.join(Paths::ROOT, "run.rb"),
          "--suite", config.suite,
          "--model", config.model,
          "--run-id", config.run_id,
          "--harness", "atlas"
        ]
        args << "--fixture" if config.fixture
        args << "--compare" if config.compare

        case config.suite
        when "tau2"
          args << "--exec" if config.tau2_exec
          args += ["--domain", config.tau2_domain, "--num-tasks", config.tau2_num_tasks.to_s]
          args += ["--tau2-root", config.tau2_root] unless config.tau2_root.to_s.strip.empty?
        when "swebench"
          args << "--eval" if config.swebench_eval
          args += ["--dataset", config.swebench_dataset]
        end

        sh!(*args, env: bench_env(config, config.run_id, tasks: false))
      end

      def compare!(config, results_dir: nil)
        dir = results_dir || Paths.results_dir_for(config.run_id)
        sh!(
          "bundle", "exec", "ruby", File.join(Paths::ROOT, "compare.rb"),
          dir, "--run-id", config.run_id,
          env: { "ATLAS_BENCH_RUN_ID" => config.run_id }
        )
      end

      def bench_env(config, run_id, tasks: true)
        env = {
          "ATLAS_BENCH_RUN_ID" => run_id,
          "ATLAS_BENCH_MODEL" => config.model,
          "RUBY_YJIT_ENABLE" => ENV.fetch("RUBY_YJIT_ENABLE", "1")
        }
        env["ATLAS_BENCH_JUDGE"] = "1" if config.judge
        env["ATLAS_BENCH_TASKS"] = config.enabled_task_ids.join(",") if tasks && config.enabled_task_ids.any?
        apply_tau2_env!(config, env)
        env
      end

      def apply_tau2_root!(config)
        root = config.tau2_root.to_s.strip
        if root.empty?
          ENV.delete("TAU2_ROOT")
        else
          ENV["TAU2_ROOT"] = File.expand_path(root)
        end
      end

      def apply_tau2_env!(config, env)
        root = config.tau2_root.to_s.strip
        return if root.empty?

        env["TAU2_ROOT"] = File.expand_path(root)
      end

      def sh!(script_or_first, *rest, env: {})
        if script_or_first.to_s.end_with?(".rb")
          cmd = ["bundle", "exec", "ruby", File.join(Paths::ROOT, script_or_first), *rest]
        else
          cmd = [script_or_first, *rest].flatten.compact.map(&:to_s)
        end

        merged = ENV.to_h.merge(env)
        @log.call("+ #{cmd.join(' ')}")
        stdout, status = Open3.capture2e(merged, *cmd, chdir: @repo)
        stdout.to_s.each_line { |line| @log.call(line.chomp) }
        code = status.exitstatus
        @log.call("exit #{code}") unless code.zero?
        code
      end
    end
  end
end
