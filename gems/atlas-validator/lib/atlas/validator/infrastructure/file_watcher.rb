# frozen_string_literal: true

module Atlas
  module Validator
    # Lightweight mtime poller — no Listen gem required.
    class FileWatcher
      def initialize(paths:, interval: 1.0, sleeper: Kernel)
        @paths = Array(paths)
        @interval = interval
        @sleeper = sleeper
      end

      def snapshot
        files.each_with_object({}) do |path, acc|
          acc[path] = File.mtime(path).to_f if File.file?(path)
        end
      end

      def files
        @paths.flat_map do |path|
          if File.directory?(path)
            Dir.glob(File.join(path, "**", "*.{rb,yml,yaml}"))
          elsif File.file?(path)
            [path]
          else
            []
          end
        end.uniq
      end

      def poll(previous)
        current = snapshot
        [current, current != previous]
      end

      def watch(previous: nil)
        state = previous || snapshot
        loop do
          @sleeper.sleep(@interval)
          state, changed = poll(state)
          yield files if changed
        end
      end
    end
  end
end
