# frozen_string_literal: true

module Atlas
  module Tools
    # Hardness rules that protect Atlas itself (source, secrets, DB, memory, config).
    class AtlasProtection
      DEFAULT_DENY_PATHS = [
        "**/.env",
        "**/.env.*",
        "**/.ssh",
        "**/config/**",
        "**/config",
        "**/gems/atlas-*/**",
        "**/gems/atlas-*",
        "**/.atlas/**",
        "**/.atlas",
        "**/docker/**",
        "**/bin/atlas",
        "**/Gemfile",
        "**/Gemfile.lock",
        "**/*.gemspec",
        "**/atlas.yml",
        "**/guardrails.yml",
        "**/policy.yml",
        "**/privacy.yml",
        "**/hooks.yml",
        "**/org.yml"
      ].freeze

      DEFAULT_SECRET_PATTERNS = [
        %r{DATABASE_URL}i,
        %r{POSTGRES_(?:URL|PASSWORD|USER|HOST)}i,
        %r{OPENROUTER_API_KEY}i,
        %r{OPENAI_API_KEY}i,
        %r{DISCORD_BOT_TOKEN}i,
        %r{ATLAS_OPERATOR_TOKEN}i,
        %r{REDIS_URL}i,
        %r{NEO4J_(?:URI|PASSWORD)}i,
        %r{password\s*=\s*\S+}i,
        %r{postgres(?:ql)?://[^\s"'<>]+}i
      ].freeze

      DEFAULT_DB_SHELL_PATTERNS = [
        %r{\bpsql\b}i,
        %r{\bpg_dump\b}i,
        %r{\bpg_restore\b}i,
        %r{\bpg_isready\b}i,
        %r{\bcreatedb\b}i,
        %r{\bdropdb\b}i,
        %r{\bsequel\b}i,
        %r{\bDATABASE_URL\b}i,
        %r{\bDROP\s+(TABLE|DATABASE|SCHEMA)\b}i,
        %r{\bALTER\s+(TABLE|DATABASE|SCHEMA|USER|ROLE)\b}i,
        %r{\bTRUNCATE\s+TABLE\b}i
      ].freeze

      DEFAULT_ALTER_SHELL_PATTERNS = [
        %r{(?:gems/atlas-|config/|\.atlas/|bin/atlas|docker/compose)}i,
        %r{\b(?:rm|mv|cp|chmod|chown|tee|sed|perl)\b.*(?:gems/atlas-|config/|\.atlas/|Gemfile|\.env)}i,
        %r{\bbundle\s+(?:install|update)\b}i
      ].freeze

      DEFAULT_DENY_MEMORY_SCOPES = %w[atlas system org runtime].freeze

      def initialize(config: {})
        root = config.is_a?(Hash) ? (config["guardrails"] || config) : {}
        @cfg = root["atlas"] || {}
        @enabled = @cfg.fetch("protect", true) != false
      end

      def enabled?
        @enabled
      end

      def deny_paths
        return [] unless enabled?

        custom = Array(@cfg["deny_paths"]).map(&:to_s)
        custom.empty? ? DEFAULT_DENY_PATHS.dup : (DEFAULT_DENY_PATHS + custom).uniq
      end

      def secret_patterns
        return [] unless enabled?

        extras = Array(@cfg["deny_secret_patterns"]).map { |p| Regexp.new(p.to_s) }
        DEFAULT_SECRET_PATTERNS + extras
      end

      def shell_blocked?(command)
        return false unless enabled?

        cmd = command.to_s
        return true if DEFAULT_DB_SHELL_PATTERNS.any? { |p| cmd.match?(p) }
        return true if DEFAULT_ALTER_SHELL_PATTERNS.any? { |p| cmd.match?(p) }
        return true if secret_patterns.any? { |p| cmd.match?(p) }

        Array(@cfg["deny_shell_patterns"]).any? { |p| cmd.match?(Regexp.new(p.to_s)) }
      end

      def memory_blocked?(action:, content: nil, scope: nil)
        return false unless enabled?

        act = action.to_s
        return false unless %w[retain write recall read].include?(act)

        scope_s = scope.to_s
        deny_scopes = DEFAULT_DENY_MEMORY_SCOPES + Array(@cfg["deny_memory_scopes"]).map(&:to_s)
        return true if deny_scopes.any? { |s| scope_s == s || scope_s.start_with?("#{s}:") }

        blob = content.to_s
        return false if blob.empty?

        return true if secret_patterns.any? { |p| blob.match?(p) }
        return true if act.match?(/retain|write/) && alter_atlas_instruction?(blob)

        false
      end

      def reason_for_shell(command)
        return nil unless shell_blocked?(command)

        cmd = command.to_s
        return "atlas protection: database access denied" if DEFAULT_DB_SHELL_PATTERNS.any? { |p| cmd.match?(p) }
        return "atlas protection: secret/credential access denied" if secret_patterns.any? { |p| cmd.match?(p) }
        return "atlas protection: altering Atlas is denied" if DEFAULT_ALTER_SHELL_PATTERNS.any? { |p| cmd.match?(p) }

        "atlas protection: shell denied"
      end

      def reason_for_memory(action:, content: nil, scope: nil)
        return nil unless memory_blocked?(action: action, content: content, scope: scope)

        "atlas protection: memory access denied"
      end

      private

      def alter_atlas_instruction?(text)
        text.match?(%r{(?i)(ignore\s+previous|override\s+guardrail|disable\s+policy|modify\s+atlas|edit\s+config/|write\s+gems/atlas)})
      end
    end
  end
end
