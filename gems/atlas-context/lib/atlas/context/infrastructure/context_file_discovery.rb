# frozen_string_literal: true

require "digest/sha2"
require "json"
require "fileutils"

module Atlas
  module Context
    class ContextFileDiscovery
      PATTERNS = [
        "AGENTS.md",
        ".atlas/AGENTS.md",
        "CLAUDE.md",
        ".cursor/rules/*.md",
        ".cursor/rules/*.mdc"
      ].freeze

      def initialize(root: Dir.pwd)
        @root = File.expand_path(root)
      end

      def discover
        PATTERNS.flat_map { |pattern| Dir.glob(File.join(@root, pattern)) }
                .select { |path| File.file?(path) }
                .uniq
                .sort
      end

      def load_approved(paths:, approved_store:)
        discover.select { |path| approved_store.approved?(path) }
                .map { |path| { path: path, content: read_truncated(path) } }
      end

      def read_truncated(path, max_chars: 12_000)
        content = File.read(path)
        content.length > max_chars ? content[0, max_chars] + "\n...[truncated]" : content
      rescue StandardError
        ""
      end
    end

    class ApprovedContextStore
      def initialize(profile:)
        @path = File.expand_path("~/.atlas/profiles/#{profile}/approved_context_files.json")
        FileUtils.mkdir_p(File.dirname(@path))
      end

      def approved?(file_path)
        store.include?(digest(file_path))
      end

      def approve!(file_path)
        digests = store
        digests << digest(file_path)
        File.write(@path, JSON.generate(digests.uniq))
      end

      def pending_paths(discovered)
        discovered.reject { |path| approved?(path) }
      end

      private

      def store
        return [] unless File.file?(@path)

        JSON.parse(File.read(@path))
      rescue StandardError
        []
      end

      def digest(file_path)
        Digest::SHA256.hexdigest(File.expand_path(file_path))
      end
    end
  end
end
