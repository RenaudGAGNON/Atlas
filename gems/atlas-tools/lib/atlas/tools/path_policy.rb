# frozen_string_literal: true

module Atlas
  module Tools
    # Filesystem hardness: deny-list paths + optional write-root allow-list.
    # Resolves via expand_path / realpath to reduce symlink escapes.
    class PathPolicy
      def initialize(deny_paths: [], allow_write_roots: [])
        @deny_paths = Array(deny_paths).map(&:to_s).reject(&:empty?)
        @allow_write_roots = Array(allow_write_roots).map(&:to_s).reject(&:empty?)
      end

      def self.from_config(config)
        root = config.is_a?(Hash) ? (config["guardrails"] || config) : {}
        fs = root["filesystem"] || {}
        new(
          deny_paths: Array(fs["deny_paths"]),
          allow_write_roots: Array(fs["allow_write_roots"])
        )
      end

      def self.open
        new
      end

      def denied?(path, cwd: Dir.pwd)
        absolute = resolve(path, cwd)
        @deny_paths.any? { |pattern| match_path?(absolute, pattern, cwd) }
      end

      def readable?(path, cwd: Dir.pwd)
        !denied?(path, cwd: cwd)
      end

      def writable?(path, cwd: Dir.pwd)
        return false if denied?(path, cwd: cwd)

        absolute = resolve(path, cwd)
        root = File.expand_path(cwd)
        within_cwd = absolute == root || absolute.start_with?("#{root}/")
        return false unless within_cwd
        return true if @allow_write_roots.empty?

        @allow_write_roots.any? do |rel|
          allowed = File.expand_path(rel, cwd)
          absolute == allowed || absolute.start_with?("#{allowed}/")
        end
      end

      def resolve(path, cwd)
        expanded = File.expand_path(path.to_s, cwd)
        return File.realpath(expanded) if File.exist?(expanded)

        parts = []
        cursor = expanded
        until File.exist?(cursor) || cursor == File.dirname(cursor)
          parts.unshift(File.basename(cursor))
          cursor = File.dirname(cursor)
        end
        base = File.exist?(cursor) ? File.realpath(cursor) : cursor
        File.join(base, *parts)
      rescue StandardError
        File.expand_path(path.to_s, cwd)
      end

      private

      def match_path?(absolute, pattern, cwd)
        pat = pattern.to_s.sub(/\A~(?=\/|\z)/) { File.expand_path("~") }
        if pat.include?("*")
          core = pat.sub(%r{\A\*\*/}, "").sub(%r{/\*\*\z}, "").sub(%r{\A\*\*}, "")
          if !core.include?("/") && !core.include?("*") && !core.empty?
            absolute.split(File::SEPARATOR).include?(core) || File.basename(absolute) == core
          else
            glob = pat.start_with?("/") || pat.start_with?("**") ? pat : "**/#{pat}"
            File.fnmatch?(glob, absolute, File::FNM_PATHNAME | File::FNM_DOTMATCH | File::FNM_EXTGLOB) ||
              File.fnmatch?(glob, absolute, File::FNM_DOTMATCH | File::FNM_EXTGLOB)
          end
        else
          root = File.expand_path(pat, cwd)
          absolute == root || absolute.start_with?("#{root}/")
        end
      end
    end
  end
end
