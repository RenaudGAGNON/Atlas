# frozen_string_literal: true

require "yaml"
require_relative "path_policy"
require_relative "shell_filter"
require_relative "atlas_protection"

module Atlas
  module Tools
    class ParametricGuardrails
      Check = Data.define(:ok, :reason) do
        def self.pass
          new(ok: true, reason: nil)
        end

        def self.fail(reason)
          new(ok: false, reason: reason.to_s)
        end
      end

      FS_PATH_TOOLS = %w[read_file write_file patch_file grep].freeze

      def initialize(config: {})
        @config = config || {}
        @atlas_protection = AtlasProtection.new(config: @config)
        fs_root = (@config["guardrails"] || @config)["filesystem"] || {}
        deny = Array(fs_root["deny_paths"]) + @atlas_protection.deny_paths
        @path_policy = PathPolicy.new(
          deny_paths: deny.uniq,
          allow_write_roots: Array(fs_root["allow_write_roots"])
        )
      end

      attr_reader :path_policy, :atlas_protection

      def self.load_default
        path = ENV.fetch("ATLAS_GUARDRAILS_CONFIG", nil)
        path = File.expand_path("../../../../../../config/guardrails.yml", __dir__) if path.to_s.empty?
        return new unless File.file?(path)

        new(config: YAML.safe_load_file(path) || {})
      rescue StandardError
        new
      end

      def check_input(tool:, params:, context:)
        return Check.fail("empty input") if deny_if_empty? && params.to_h.empty?
        return Check.fail("input too long") if input_too_long?(params)
        return Check.fail("subagent depth exceeded") if subagent_blocked?(context)
        return Check.fail("max subagents per turn exceeded") if subagent_spawn_blocked?(tool, context)

        fs = check_filesystem(tool, params, context)
        return fs unless fs.ok

        mem = check_memory(tool, params)
        return mem unless mem.ok

        command = params[:command] || params["command"]
        if tool.to_s == "shell" && command
          atlas_reason = @atlas_protection.reason_for_shell(command)
          return Check.fail(atlas_reason) if atlas_reason
          return Check.fail("guardrail denied shell pattern") if deny_shell?(command, context)
        end

        Check.pass
      end

      def check_output(response)
        limit = Integer(dig("output", "max_tool_result_bytes") || 0)
        return Check.pass unless limit.positive?

        bytes = response.respond_to?(:text_content) ? response.text_content.bytesize : response.to_s.bytesize
        bytes > limit ? Check.fail("tool result too large") : Check.pass
      end

      def max_subagent_depth
        Integer(dig("subagent", "max_depth") || 2)
      end

      def max_subagents_per_turn
        Integer(dig("subagent", "max_per_turn") || 3)
      end

      def allow_hosts
        Array(dig("network", "allow_hosts"))
      end

      private

      def dig(*keys)
        (@config["guardrails"] || @config).dig(*keys)
      end

      def deny_if_empty?
        dig("input", "deny_if_empty") == true
      end

      def input_too_long?(params)
        max = Integer(dig("input", "max_length") || 0)
        return false unless max.positive?

        params.to_h.to_s.length > max
      end

      def subagent_blocked?(context)
        depth = context.respond_to?(:subagent_depth) ? context.subagent_depth.to_i : 0
        depth > max_subagent_depth
      end

      def subagent_spawn_blocked?(tool, context)
        return false unless %w[invoke_subagent route_to_role].include?(tool.to_s)
        return false unless context.respond_to?(:subagent_spawn_count)

        context.subagent_spawn_count.to_i >= max_subagents_per_turn
      end

      def check_filesystem(tool, params, context)
        return Check.pass unless FS_PATH_TOOLS.include?(tool.to_s)

        path = params[:path] || params["path"]
        return Check.pass if path.to_s.empty? && tool.to_s == "grep"

        cwd = context.respond_to?(:cwd) ? context.cwd : Dir.pwd
        target = path.to_s.empty? ? "." : path.to_s

        if %w[write_file patch_file].include?(tool.to_s)
          return Check.fail("path denied by guardrails") unless @path_policy.writable?(target, cwd: cwd)
        elsif @path_policy.denied?(target, cwd: cwd)
          return Check.fail("path denied by guardrails")
        end

        Check.pass
      end

      def check_memory(tool, params)
        return Check.pass unless tool.to_s == "memory"

        reason = @atlas_protection.reason_for_memory(
          action: params[:action] || params["action"],
          content: params[:content] || params["content"],
          scope: params[:scope] || params["scope"]
        )
        reason ? Check.fail(reason) : Check.pass
      end

      def deny_shell?(command, context)
        cwd = context.respond_to?(:cwd) ? context.cwd : Dir.pwd
        patterns = Array(dig("shell", "deny_patterns")).map { |p| Regexp.new(p) }
        return true if patterns.any? { |pattern| command.to_s.match?(pattern) }

        ShellFilter.blocked?(
          command,
          allow_hosts: allow_hosts,
          path_policy: @path_policy,
          cwd: cwd
        )
      end
    end
  end
end
