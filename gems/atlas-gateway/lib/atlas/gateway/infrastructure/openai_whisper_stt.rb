# frozen_string_literal: true

require "json"
require "net/http"
require "securerandom"
require "uri"

module Atlas
  module Gateway
    # OpenAI-compatible Whisper transcriptions API (multipart).
    class OpenaiWhisperStt
      include Atlas::Ports::SpeechToText

      DEFAULT_BASE_URL = "https://api.openai.com/v1"
      DEFAULT_MODEL = "whisper-1"

      def initialize(
        api_key: ENV.fetch("OPENAI_API_KEY", nil),
        base_url: DEFAULT_BASE_URL,
        model: DEFAULT_MODEL,
        language: nil,
        http: Net::HTTP
      )
        @api_key = api_key.to_s
        @base_url = base_url.to_s
        @model = model.to_s
        @language = language
        @http = http
      end

      def transcribe(audio:, filename:, content_type: nil, language: nil)
        raise Error, "missing OpenAI API key for STT" if @api_key.empty?

        boundary = "----AtlasStt#{SecureRandom.hex(12)}"
        body = multipart_body(
          boundary: boundary,
          audio: audio,
          filename: filename.to_s.empty? ? "audio.ogg" : filename.to_s,
          content_type: content_type,
          language: language || @language
        )

        uri = URI.parse("#{@base_url.chomp('/')}/audio/transcriptions")
        response = @http.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 120) do |http|
          request = Net::HTTP::Post.new(uri)
          request["Authorization"] = "Bearer #{@api_key}"
          request["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
          request.body = body
          http.request(request)
        end

        unless response.is_a?(Net::HTTPSuccess)
          raise Error, "Whisper STT failed (HTTP #{response.code}): #{response.body.to_s[0, 200]}"
        end

        parse_transcript(response.body)
      end

      private

      def multipart_body(boundary:, audio:, filename:, content_type:, language:)
        parts = []
        parts << form_field(boundary, "model", @model)
        parts << form_field(boundary, "response_format", "json")
        parts << form_field(boundary, "language", language.to_s) if language && !language.to_s.empty?
        ctype = content_type.to_s.empty? ? guess_content_type(filename) : content_type
        parts << file_field(boundary, "file", filename, ctype, audio)
        parts << "--#{boundary}--\r\n".b
        parts.map(&:b).join
      end

      def form_field(boundary, name, value)
        "--#{boundary}\r\nContent-Disposition: form-data; name=\"#{name}\"\r\n\r\n#{value}\r\n".b
      end

      def file_field(boundary, name, filename, content_type, bytes)
        safe_name = filename.gsub('"', "_")
        header = +"--#{boundary}\r\n"
        header << "Content-Disposition: form-data; name=\"#{name}\"; filename=\"#{safe_name}\"\r\n"
        header << "Content-Type: #{content_type}\r\n\r\n"
        header.b << bytes.b << "\r\n".b
      end

      def guess_content_type(filename)
        case File.extname(filename.to_s).downcase
        when ".mp3" then "audio/mpeg"
        when ".wav" then "audio/wav"
        when ".m4a", ".mp4" then "audio/mp4"
        when ".webm" then "audio/webm"
        when ".flac" then "audio/flac"
        else "audio/ogg"
        end
      end

      def parse_transcript(body)
        data = JSON.parse(body.to_s)
        (data["text"] || data[:text]).to_s.strip
      rescue JSON::ParserError
        body.to_s.strip
      end
    end
  end
end
