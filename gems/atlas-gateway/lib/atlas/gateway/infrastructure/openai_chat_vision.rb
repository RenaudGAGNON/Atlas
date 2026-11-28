# frozen_string_literal: true

require "base64"
require "json"
require "net/http"
require "uri"

module Atlas
  module Gateway
    # OpenAI-compatible chat completions vision adapter (image → text).
    class OpenaiChatVision
      include Atlas::Ports::VisionLanguage

      DEFAULT_BASE_URL = "https://api.openai.com/v1"
      DEFAULT_MODEL = "gpt-4o-mini"
      DEFAULT_PROMPT =
        "Describe this image briefly for an AI assistant. Include any visible text (OCR)."

      def initialize(
        api_key: ENV.fetch("OPENAI_API_KEY", nil),
        base_url: DEFAULT_BASE_URL,
        model: DEFAULT_MODEL,
        prompt: DEFAULT_PROMPT,
        max_tokens: 500,
        http: Net::HTTP
      )
        @api_key = api_key.to_s
        @base_url = base_url.to_s
        @model = model.to_s
        @prompt = prompt.to_s.empty? ? DEFAULT_PROMPT : prompt.to_s
        @max_tokens = max_tokens.to_i
        @http = http
      end

      def describe(image:, filename:, content_type: nil, prompt: nil)
        raise Error, "missing API key for vision" if @api_key.empty?

        mime = content_type.to_s.empty? ? guess_mime(filename) : content_type.to_s.split(";", 2).first.strip
        data_url = "data:#{mime};base64,#{Base64.strict_encode64(image.to_s.b)}"
        text_prompt = prompt.to_s.empty? ? @prompt : prompt.to_s

        payload = {
          model: @model,
          max_tokens: @max_tokens.positive? ? @max_tokens : 500,
          messages: [
            {
              role: "user",
              content: [
                { type: "text", text: text_prompt },
                { type: "image_url", image_url: { url: data_url } }
              ]
            }
          ]
        }

        uri = URI.parse("#{@base_url.chomp('/')}/chat/completions")
        response = @http.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 120) do |http|
          request = Net::HTTP::Post.new(uri)
          request["Authorization"] = "Bearer #{@api_key}"
          request["Content-Type"] = "application/json"
          request.body = JSON.generate(payload)
          http.request(request)
        end

        unless response.is_a?(Net::HTTPSuccess)
          raise Error, "Vision failed (HTTP #{response.code}): #{response.body.to_s[0, 200]}"
        end

        parse_content(response.body)
      end

      private

      def guess_mime(filename)
        case File.extname(filename.to_s).downcase
        when ".jpg", ".jpeg" then "image/jpeg"
        when ".gif" then "image/gif"
        when ".webp" then "image/webp"
        when ".bmp" then "image/bmp"
        else "image/png"
        end
      end

      def parse_content(body)
        data = JSON.parse(body.to_s)
        choice = Array(data["choices"]).first || {}
        message = choice["message"] || {}
        content = message["content"]
        case content
        when String
          content.strip
        when Array
          content.filter_map { |part| part.is_a?(Hash) ? part["text"] : nil }.join("\n").strip
        else
          ""
        end
      rescue JSON::ParserError
        body.to_s.strip
      end
    end
  end
end
