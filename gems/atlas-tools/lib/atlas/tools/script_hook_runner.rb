# frozen_string_literal: true

require "json"
require "open3"
require "yaml"

module Atlas
  module Tools
    class ScriptHookRunner
      include Atlas::Ports::HookRunner

      def initialize(hooks: [])
        @hooks = Array(hooks)
      end

      def self.load_default
        paths = [
          ENV.fetch("ATLAS_HOOKS_CONFIG", nil),
          File.join(Dir.pwd, ".atlas/hooks.yml"),
          File.expand_path("../../../../../../config/hooks.yml", __dir__)
        ].compact
        path = paths.find { |candidate| File.file?(candidate) }
        return NoopHookRunner.new unless path

        raw = YAML.safe_load_file(path) || {}
        new(hooks: Array(raw["hooks"]))
      rescue StandardError
        NoopHookRunner.new
      end

      def emit(event:, payload: {})
        params = payload[:params] || payload["params"]
        matching = @hooks.select { |hook| matches?(hook, event, payload) }
        matching.reduce(HookOutcome.allow(params: params)) do |outcome, hook|
          return outcome if outcome.deny?

          run_script(hook, event, payload.merge(params: outcome.params || params))
        end
      end

      private

      def matches?(hook, event, payload)
        return false unless hook["event"].to_s == event.to_s

        matcher = hook["matcher"] || {}
        tool = payload[:tool] || payload["tool"]
        expected = matcher["tool"] || matcher[:tool]
        expected.nil? || expected.to_s == tool.to_s
      end

      def run_script(hook, event, payload)
        command = hook["run"].to_s
        return HookOutcome.allow(params: payload[:params]) if command.empty?

        stdin = JSON.generate(event: event.to_s, **stringify_keys(payload))
        stdout, stderr, status = Open3.capture3(command, stdin_data: stdin, chdir: Dir.pwd)
        parse_script_result(stdout, stderr, status, payload[:params])
      end

      def parse_script_result(stdout, stderr, status, params)
        unless status.success?
          return HookOutcome.deny(stderr.strip.empty? ? "hook exit #{status.exitstatus}" : stderr.strip)
        end

        parsed = {}
        begin
          parsed = JSON.parse(stdout.to_s) unless stdout.to_s.strip.empty?
        rescue JSON::ParserError
          parsed = {}
        end
        decision = parsed["decision"].to_s
        case decision
        when "deny" then HookOutcome.deny(parsed["reason"] || "hook denied")
        when "modify" then HookOutcome.modify(parsed["params"] || params)
        else HookOutcome.allow(params: parsed["params"] || params)
        end
      end

      def stringify_keys(hash)
        hash.to_h.transform_keys(&:to_s).transform_values do |value|
          value.is_a?(Hash) ? stringify_keys(value) : value
        end
      end
    end
  end
end
