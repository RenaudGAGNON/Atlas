# frozen_string_literal: true

module Atlas
  module Memory
    class L0Projector
      DEFAULT_MAX_CHARS = 8_192

      def initialize(root: nil, max_chars: DEFAULT_MAX_CHARS)
        @root = root || MemoryPaths.root
        @max_chars = max_chars
      end

      def sync_user!(content)
        write_projection(File.join(@root, "user", "USER.md"), content)
      end

      def sync_memory!(content)
        write_projection(File.join(@root, "user", "MEMORY.md"), content)
      end

      def sync_project!(slug, content)
        dir = File.join(@root, "projects", slug.to_s)
        FileUtils.mkdir_p(dir)
        write_projection(File.join(dir, "MEMORY.md"), content)
      end

      private

      def write_projection(path, content)
        FileUtils.mkdir_p(File.dirname(path))
        truncated = truncate(content.to_s)
        File.write(path, truncated)
        path
      end

      def truncate(text)
        return text if text.length <= @max_chars

        "#{text[0, @max_chars - 3]}..."
      end
    end
  end
end

require "fileutils"
