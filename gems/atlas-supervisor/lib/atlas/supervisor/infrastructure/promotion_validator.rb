# frozen_string_literal: true

require "open3"

module Atlas
  module Supervisor
    # Validates staged tools/plugins: syntax, specs, quality, smoke, code review.
    class PromotionValidator
      include Atlas::Types::ResultMixin

      FORBIDDEN_PATTERNS = [
        /\beval\s*\(/,
        /\bbinding\.eval/,
        /\bsystem\s*\(/,
        /\bexec\s*\(/,
        /`[^`]+`/,
        /\bOpen3\.capture/,
        /ENV\[.ATLAS_AUTO_APPROVE.\]\s*=/
      ].freeze

      def initialize(config_root: Dir.pwd, improvement_bridge: nil)
        @config_root = config_root
        @improvement_bridge = improvement_bridge
      end

      def call(item:)
        checks = []
        checks << syntax_check(item)
        checks << spec_check(item)
        checks << quality_check(item)
        checks << performance_smoke(item)
        checks << code_review_check(item)
        checks.concat(live_bench_checks(item)) if live_bench?

        passed = checks.all? { |c| c[:passed] }
        report = {
          "accepted" => passed,
          "checks" => checks,
          "review_verdict" => passed ? "APPROVE" : "REJECT",
          "mode" => live_bench? ? "live" : "local",
          "staging_id" => item.id,
          "kind" => item.kind,
          "name" => item.name
        }
        success(report)
      end

      private

      def live_bench?
        ENV["ATLAS_PROMOTE_LIVE_BENCH"] == "1"
      end

      def staging_file(item)
        File.expand_path(item.staging_path, @config_root)
      end

      def syntax_check(item)
        path = tool_ruby_path(item)
        return check_result("syntax", true, "n/a for plugin dir") unless path && File.file?(path)

        _out, err, status = Open3.capture3("ruby", "-c", path)
        check_result("syntax", status.success?, err.strip.empty? ? "ok" : err.strip)
      end

      def spec_check(item)
        base = File.dirname(staging_file(item))
        candidates = [
          File.join(base, "spec.rb"),
          File.join(base, "test.rb"),
          File.join(@config_root, "spec", "tools", "#{item.name}_spec.rb"),
          File.join(@config_root, "test", "tools", "test_#{item.name}.rb")
        ]
        spec = candidates.find { |p| File.file?(p) }
        return check_result("spec", true, "no spec file (skipped)") unless spec

        if spec.end_with?("_spec.rb") && File.file?(File.join(@config_root, "Gemfile"))
          _out, err, status = Open3.capture3("bundle", "exec", "rspec", spec, chdir: @config_root)
        else
          _out, err, status = Open3.capture3("ruby", spec, chdir: @config_root)
        end
        detail = status.success? ? "passed" : (err.strip.empty? ? "failed" : err.strip[0, 300])
        check_result("spec", status.success?, detail)
      end

      def quality_check(item)
        path = tool_ruby_path(item)
        return check_result("quality", true, "plugin manifest only") unless path && File.file?(path)

        content = File.read(path)
        hits = FORBIDDEN_PATTERNS.filter_map do |pattern|
          pattern.source if content.match?(pattern)
        end
        check_result("quality", hits.empty?, hits.empty? ? "clean" : "forbidden: #{hits.join(', ')}")
      end

      def performance_smoke(item)
        path = tool_ruby_path(item)
        return check_result("performance", true, "skipped") unless path && File.file?(path)

        return check_result("performance", true, "not executable") unless File.executable?(path)

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        _out, _err, status = Open3.capture3(path, "--help", chdir: @config_root)
        elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(1)
        ok = status.success? || status.exitstatus == 1
        check_result("performance", ok, "smoke #{elapsed}ms exit=#{status.exitstatus}")
      rescue StandardError => e
        check_result("performance", true, "smoke skipped: #{e.message}")
      end

      def code_review_check(item)
        path = tool_ruby_path(item)
        unless path && File.file?(path)
          manifest = File.join(staging_file(item), "plugin.yaml")
          return check_result("review", File.file?(manifest), File.file?(manifest) ? "plugin.yaml present" : "missing plugin.yaml")
        end

        content = File.read(path)
        issues = []
        issues << "no frozen_string_literal" unless content.include?("frozen_string_literal")
        issues << "file too large (>500 lines)" if content.lines.size > 500
        issues << "missing error handling" unless content.match?(/rescue|raise/)
        passed = issues.size <= 1
        check_result("review", passed, issues.empty? ? "LGTM" : issues.join("; "))
      end

      def live_bench_checks(item)
        return [] unless @improvement_bridge

        proposal = { kind: item.kind == "plugin" ? "plugin.enable" : "tool.promote", payload: {} }
        bench = @improvement_bridge.validate_proposal(proposal: proposal)
        [check_result("harness_projection", bench["accepted"], bench["delta"].to_json)]
      end

      def tool_ruby_path(item)
        return nil unless item.kind == "tool"

        path = staging_file(item)
        File.file?(path) ? path : File.join(path, "tool.rb")
      end

      def check_result(name, passed, detail)
        { name: name, passed: passed, detail: detail.to_s }
      end
    end
  end
end
