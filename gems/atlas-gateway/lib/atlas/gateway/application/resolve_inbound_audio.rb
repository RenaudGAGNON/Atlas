# frozen_string_literal: true

module Atlas
  module Gateway
    # Downloads Discord audio attachments and transcribes them via STT.
    # Returns text suitable as Atlas user_message input.
    class ResolveInboundAudio
      include Atlas::Types::ResultMixin

      DEFAULT_MAX_BYTES = 25 * 1024 * 1024
      DEFAULT_MAX_ATTACHMENTS = 3

      def initialize(stt:, downloader: nil, max_bytes: DEFAULT_MAX_BYTES, max_attachments: DEFAULT_MAX_ATTACHMENTS)
        @stt = stt
        @downloader = downloader || method(:http_download)
        @max_bytes = max_bytes.to_i
        @max_attachments = max_attachments.to_i
      end

      def call(content:, attachments: [])
        audio = Array(attachments)
                .map { |item| item.is_a?(AudioAttachment) ? item : AudioAttachment.from_h(item) }
                .select(&:audio?)
                .first(@max_attachments)

        return success(content.to_s) if audio.empty?

        transcripts = audio.map { |attachment| transcribe_one(attachment) }
        failures = transcripts.select { |item| item[:error] }
        texts = transcripts.filter_map { |item| item[:text] }.reject(&:empty?)

        if texts.empty?
          detail = failures.map { |item| item[:error] }.join("; ")
          return failure(Atlas::Types::ValidationError.new("STT failed: #{detail}"))
        end

        composed = compose(content.to_s, texts)
        success(composed)
      end

      private

      def transcribe_one(attachment)
        if attachment.url.empty?
          return { error: "missing attachment url (#{attachment.filename})" }
        end

        if attachment.size && attachment.size > @max_bytes
          return { error: "#{attachment.filename} exceeds max_bytes (#{@max_bytes})" }
        end

        bytes = @downloader.call(url: attachment.url, max_bytes: @max_bytes)
        if bytes.bytesize > @max_bytes
          return { error: "#{attachment.filename} exceeds max_bytes after download" }
        end

        text = @stt.transcribe(
          audio: bytes,
          filename: attachment.filename.empty? ? "audio.ogg" : attachment.filename,
          content_type: attachment.content_type
        ).to_s.strip

        { text: text }
      rescue StandardError => e
        { error: "#{attachment.filename}: #{e.class}: #{e.message}" }
      end

      def compose(content, transcripts)
        voice = if transcripts.size == 1
                  transcripts.first
                else
                  transcripts.map.with_index(1) { |t, i| "[audio #{i}]\n#{t}" }.join("\n\n")
                end

        if content.strip.empty?
          voice
        else
          "#{content.strip}\n\n[transcript]\n#{voice}"
        end
      end

      def http_download(url:, max_bytes:)
        require "net/http"
        require "uri"

        uri = URI.parse(url)
        raise ArgumentError, "invalid attachment url" unless uri.is_a?(URI::HTTP)

        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 60) do |http|
          request = Net::HTTP::Get.new(uri)
          response = http.request(request)
          unless response.is_a?(Net::HTTPSuccess)
            raise Error, "attachment download failed (HTTP #{response.code})"
          end

          body = response.body.to_s
          raise Error, "attachment exceeds max_bytes" if body.bytesize > max_bytes

          body
        end
      end
    end
  end
end
