# frozen_string_literal: true

module Atlas
  module Gateway
    # Downloads Discord image attachments and describes them via VisionLanguage.
    # Returns text suitable as Atlas user_message input.
    class ResolveInboundImage
      include Atlas::Types::ResultMixin

      DEFAULT_MAX_BYTES = 10 * 1024 * 1024
      DEFAULT_MAX_ATTACHMENTS = 3
      DEFAULT_PROMPT =
        "Describe this image briefly for an AI assistant. Include any visible text (OCR)."

      def initialize(
        vision:,
        downloader: nil,
        max_bytes: DEFAULT_MAX_BYTES,
        max_attachments: DEFAULT_MAX_ATTACHMENTS,
        prompt: DEFAULT_PROMPT
      )
        @vision = vision
        @downloader = downloader || method(:http_download)
        @max_bytes = max_bytes.to_i
        @max_attachments = max_attachments.to_i
        @prompt = prompt.to_s.empty? ? DEFAULT_PROMPT : prompt.to_s
      end

      def call(content:, attachments: [])
        images = Array(attachments)
                 .map { |item| item.is_a?(ImageAttachment) ? item : ImageAttachment.from_h(item) }
                 .select(&:image?)
                 .first(@max_attachments)

        return success(content.to_s) if images.empty?

        captions = images.map { |attachment| describe_one(attachment) }
        failures = captions.select { |item| item[:error] }
        texts = captions.filter_map { |item| item[:text] }.reject(&:empty?)

        if texts.empty?
          detail = failures.map { |item| item[:error] }.join("; ")
          return failure(Atlas::Types::ValidationError.new("Vision failed: #{detail}"))
        end

        success(compose(content.to_s, texts))
      end

      private

      def describe_one(attachment)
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

        text = @vision.describe(
          image: bytes,
          filename: attachment.filename.empty? ? "image.png" : attachment.filename,
          content_type: attachment.content_type,
          prompt: @prompt
        ).to_s.strip

        { text: text }
      rescue StandardError => e
        { error: "#{attachment.filename}: #{e.class}: #{e.message}" }
      end

      def compose(content, captions)
        image_block = if captions.size == 1
                        captions.first
                      else
                        captions.map.with_index(1) { |t, i| "[image #{i}]\n#{t}" }.join("\n\n")
                      end

        if content.strip.empty?
          image_block
        else
          "#{content.strip}\n\n[image]\n#{image_block}"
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
