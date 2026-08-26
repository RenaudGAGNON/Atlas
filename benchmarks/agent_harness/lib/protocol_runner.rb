# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "time"

require_relative "aggregator"
require_relative "coverage"
require_relative "paths"

module AtlasAgentHarness
  # Runs PROTOCOL.md: same suite for Atlas + Hermes → comparative report (live only).
  class ProtocolRunner
    WAVE_A_TASKS = Coverage::WAVE_A_TASKS
    SEEDS = 3
    TAU2_DOMAIN = "retail"
    TAU2_NUM_TASKS = 50

    def initialize(
      model: "openai/gpt-4o",
      seeds: SEEDS,
      tasks: WAVE_A_TASKS,
      waves: %w[check A B C],
      run_atlas: true,
      run_hermes: true,
      protocol_id: nil,
      log: nil
    )
      Paths.ensure!
      @model = model
      @protocol_id = protocol_id || Time.now.utc.strftime("%Y%m%dT%H%M%SZ")
      @seeds = seeds
      @tasks = tasks
      @waves = Array(waves).map(&:to_s)
      @run_atlas = run_atlas
      @run_hermes = run_hermes
      @external_log = log
      @waves_run = []
      @results_dir = Paths.results_dir_for(@protocol_id)
      ENV["ATLAS_BENCH_RESULTS_DIR"] = @results_dir
      @log_path = File.join(@results_dir, "protocol.log")
    end

    def call
      abort("OPENROUTER_API_KEY or OPENAI_API_KEY required (dry mode removed)") unless llm_configured?

      coverage = Coverage.probe(
        tau2_root: File.directory?(Paths::TAU2_ROOT) ? Paths::TAU2_ROOT : ENV["TAU2_ROOT"],
        hermes_import_root: Paths::HERMES
      )
      log "protocol_id=#{@protocol_id} mode=live model=#{@model} seeds=#{@seeds} tasks=#{@tasks.length} waves=#{@waves.join(',')}"
      log "results_dir=#{@results_dir}"
      log Coverage.summarize(coverage)

      unless coverage[:hermes_cli]
        abort("hermes CLI missing — install https://github.com/NousResearch/hermes-agent (dry mode removed)")
      end

      run_self_check if @waves.include?("check")
      run_wave_a(coverage) if @waves.include?("A")
      run_wave_b(coverage) if @waves.include?("B")
      run_wave_c(coverage) if @waves.include?("C")

      agg = Aggregator.new(results_dir: @results_dir, protocol_id: @protocol_id)
      data = agg.report(
        coverage: coverage,
        waves_run: @waves_run,
        model: @model,
        seeds: @seeds,
        mode: "live"
      )
      json_path = Paths.report_json_path(@results_dir, @protocol_id)
      md_path = Paths.report_md_path(@results_dir, @protocol_id)
      File.write(json_path, JSON.pretty_generate(data))
      File.write(md_path, agg.to_markdown(data))
      log "wrote #{md_path}"
      { report: data, json_path: json_path, md_path: md_path, log_path: @log_path }
    end

    private

    def llm_configured?
      !ENV.fetch("OPENROUTER_API_KEY", "").strip.empty? ||
        !ENV.fetch("OPENAI_API_KEY", "").strip.empty?
    end

    def run_self_check
      # Schema / import smoke only (no agent dry-run).
      ok = %w[atlas hermes].all? do |harness|
        sh!(
          "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/tau2.rb"), "import",
          "--fixture", "--harness", harness, "--run-id", "#{@protocol_id}-check",
          "--out-dir", @results_dir
        ) && sh!(
          "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/swebench.rb"), "import",
          "--fixture", "--harness", harness, "--run-id", "#{@protocol_id}-check",
          "--out-dir", @results_dir
        )
      end
      record_wave("check", ok ? "ok" : "fail", ok ? "fixture import self-check" : "self-check failed")
      abort("self-check failed — stop protocole") unless ok
    end

    def run_wave_a(_coverage)
      atlas_ok = @run_atlas
      hermes_ok = @run_hermes

      (1..@seeds).each do |i|
        sid = seed_id(i)
        ENV["ATLAS_BENCH_TASKS"] = @tasks.join(",")
        ENV["ATLAS_BENCH_RUN_ID"] = sid
        ENV["ATLAS_BENCH_MODEL"] = @model
        ENV.delete("ATLAS_BENCH_DRY")
        ENV["ATLAS_BENCH_JUDGE"] = "1"

        if @run_atlas
          status = sh_status!("bundle", "exec", "ruby", File.join(Paths::ROOT, "run_atlas.rb"))
          atlas_ok &&= (status == 0)
        end

        if @run_hermes
          status = sh_status!("bundle", "exec", "ruby", File.join(Paths::ROOT, "run_hermes.rb"))
          hermes_ok &&= (status == 0)
          if status == 2
            record_wave("A", "fail", "hermes CLI missing")
            hermes_ok = false
            break
          end
        end
      end

      record_wave(
        "A",
        (atlas_ok && hermes_ok) ? "ok" : (atlas_ok || hermes_ok ? "partial" : "fail"),
        "seeds=#{@seeds} atlas=#{atlas_ok} hermes=#{hermes_ok}"
      )
    end

    def run_wave_b(coverage)
      sid = seed_id(1)
      import_external_pair!(
        wave: "B",
        sid: sid,
        coverage: coverage,
        fixture_cmd: ->(harness) {
          [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/tau2.rb"), "import",
            "--fixture", "--harness", harness, "--run-id", sid,
            "--out-dir", @results_dir
          ]
        },
        per_harness_paths: ->(harness) { Paths.tau2_results_for(harness) },
        shared_path: Paths::TAU2_RESULTS,
        import_shared: ->(harness, path) {
          [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/tau2.rb"), "import",
            "--results", path, "--harness", harness, "--run-id", sid,
            "--out-dir", @results_dir
          ]
        },
        live_exec: -> {
          tau2_root = File.directory?(Paths::TAU2_ROOT) ? Paths::TAU2_ROOT : ENV["TAU2_ROOT"]
          return nil unless coverage[:tau2_cli] || (tau2_root && File.directory?(tau2_root))

          [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/tau2.rb"), "exec",
            "--domain", TAU2_DOMAIN,
            "--agent-llm", @model,
            "--user-llm", ENV.fetch("ATLAS_BENCH_USER_MODEL", @model),
            "--num-tasks", TAU2_NUM_TASKS.to_s,
            "--harness", "other",
            "--run-id", sid,
            "--out-dir", @results_dir,
            *(tau2_root ? ["--tau2-root", tau2_root] : [])
          ]
        },
        skip_hint: "drop imports/tau2/{atlas,hermes}/results.json (or fixtures)"
      )
    end

    def run_wave_c(coverage)
      sid = seed_id(1)
      preds_shared = File.file?(Paths::SWE_PREDICTIONS) ? Paths::SWE_PREDICTIONS : nil

      import_external_pair!(
        wave: "C",
        sid: sid,
        coverage: coverage,
        fixture_cmd: ->(harness) {
          [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/swebench.rb"), "import",
            "--fixture", "--harness", harness, "--run-id", sid,
            "--out-dir", @results_dir
          ]
        },
        per_harness_paths: ->(harness) { Paths.swe_report_for(harness) },
        shared_path: Paths::SWE_REPORT,
        import_shared: ->(harness, path) {
          preds = Paths.swe_predictions_for(harness)
          preds = preds_shared if !File.file?(preds) && preds_shared
          cmd = [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/swebench.rb"), "import",
            "--report", path, "--harness", harness, "--run-id", sid,
            "--out-dir", @results_dir
          ]
          cmd += ["--predictions", preds] if preds && File.file?(preds)
          cmd
        },
        live_exec: -> {
          return nil unless preds_shared && coverage[:swebench_cli] && coverage[:docker]

          [
            "bundle", "exec", "ruby", File.join(Paths::ROOT, "adapters/swebench.rb"), "eval",
            "--predictions", preds_shared, "--dataset", "lite",
            "--harness", "other", "--run-id", sid,
            "--out-dir", @results_dir
          ]
        },
        skip_hint: "drop imports/swebench/{atlas,hermes}/report.json (or fixtures)"
      )
    end

    def import_external_pair!(wave:, sid:, coverage:, fixture_cmd:, per_harness_paths:, shared_path:, import_shared:, live_exec:, skip_hint:)
      atlas_p = per_harness_paths.call("atlas")
      hermes_p = per_harness_paths.call("hermes")
      if File.file?(atlas_p) && File.file?(hermes_p)
        ok = sh!(*import_shared.call("atlas", atlas_p)) && sh!(*import_shared.call("hermes", hermes_p))
        record_wave(wave, ok ? "ok" : "fail", "imported per-harness #{wave}")
        return
      end

      if File.file?(shared_path)
        record_wave(
          wave, "skip",
          "shared #{shared_path} found — copy to imports/.../atlas/ and .../hermes/ for a fair pair"
        )
        return
      end

      exec_cmd = live_exec.call
      if exec_cmd
        ok = sh!(*exec_cmd)
        record_wave(wave, ok ? "partial" : "fail", "exec #{wave} (harness=other — provide per-harness imports for fair winner)")
        return
      end

      ok = %w[atlas hermes].all? { |h| sh!(*fixture_cmd.call(h)) }
      record_wave(
        wave,
        ok ? "fixture" : "fail",
        ok ? "fixture both harnesses (#{skip_hint} for live signal)" : "fixture import failed"
      )
    end

    def seed_id(i)
      "#{@protocol_id}-s#{i}"
    end

    def sh!(*parts)
      sh_status!(*parts).zero?
    end

    def sh_status!(*parts)
      cmd = parts.flatten.compact.map(&:to_s)
      env = ENV.to_h.merge(
        "ATLAS_BENCH_MODEL" => @model,
        "RUBY_YJIT_ENABLE" => ENV.fetch("RUBY_YJIT_ENABLE", "1")
      )
      log "+ #{cmd.join(' ')}"
      repo = File.expand_path("../..", Paths::ROOT)
      stdout, status = Open3.capture2e(env, *cmd, chdir: repo)
      log stdout.to_s.strip
      status.exitstatus
    end

    def record_wave(wave, status, detail)
      @waves_run << { "wave" => wave, "status" => status, "detail" => detail, "at" => Time.now.utc.iso8601 }
      log "wave #{wave} #{status}: #{detail}"
    end

    def log(msg)
      line = "[#{Time.now.utc.iso8601}] #{msg}"
      @external_log ? @external_log.call(line) : warn(line)
      File.open(@log_path, "a") { |f| f.puts(line) }
    end
  end
end
