# frozen_string_literal: true

require "open3"
require "tmpdir"

module Atlas
  module Gateway
    # Local whisper.cpp / openai-whisper CLI adapter (no network).
    #
    # Config examples:
    #   command: ["whisper-cli", "-m", "/models/ggml-base.bin", "-f", "%{file}", "-nt"]
    #   command: ["whisper", "%{file}", "--model", "base", "--output_format", "txt"]
    class WhisperCliStt
      include Atlas::Ports::SpeechToText

      DEFAULT_COMMAND = ["whisper-cli", "-m", "models/ggml-base.bin", "-f", "%{file}", "-nt"].freeze

      def initialize(command: DEFAULT_COMMAND, timeout: 120)
        @command = Array(command)
        @timeout = timeout.to_i
      end

      def transcribe(audio:, filename:, content_type: nil, language: nil)
        raise Error, "whisper CLI command empty" if @command.empty?

        Dir.mktmpdir("atlas-stt-") do |dir|
          path = File.join(dir, safe_filename(filename))
          File.binwrite(path, audio)

          argv = @command.map { |part| format_part(part, path, language) }
          stdout, stderr, status = Open3.capture3(*argv)
          unless status.success?
            raise Error, "whisper CLI failed (#{status.exitstatus}): #{stderr.to_s[0, 300]}"
          end

          extract_text(stdout, path)
        end
      end

      private

      def safe_filename(filename)
        name = File.basename(filename.to_s)
        name = "audio.ogg" if name.empty? || name == "." || name == ".."
        name.gsub(/[^\w.\-]+/, "_")
      end

      def format_part(part, path, language)
        part.to_s
            .gsub("%{file}", path)
            .gsub("%{language}", language.to_s)
      end

      def extract_text(stdout, path)
        txt_sidecar = "#{path}.txt"
        if File.file?(txt_sidecar)
          return File.read(txt_sidecar).to_s.strip
        end

        stdout.to_s.lines.map(&:strip).reject(&:empty?).join("\n")
      end
    end
  end
end
