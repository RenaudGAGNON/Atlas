# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Memory
    class OpenaiEmbedding
      DEFAULT_BASE_URL = "https://api.openai.com/v1"
      DEFAULT_MODEL = "text-embedding-3-small"
      DEFAULT_DIMENSIONS = 1536

      def initialize(
        api_key: ENV.fetch("OPENAI_API_KEY", nil),
        base_url: DEFAULT_BASE_URL,
        model: DEFAULT_MODEL,
        transport: nil
      )
        @api_key = api_key
        @base_url = base_url
        @model = model
        @transport = transport
      end

      def dimensions
        DEFAULT_DIMENSIONS
      end

      def embed(text)
        return HashEmbedding.new.embed(text) if @api_key.nil? || @api_key.empty?

        payload = { model: @model, input: text.to_s }
        body = transport.call(payload: payload, api_key: @api_key, base_url: @base_url)
        extract_vector(body)
      end

      private

      def transport
        @transport || method(:http_transport)
      end

      def http_transport(payload:, api_key:, base_url:)
        uri = URI.parse("#{base_url.to_s.chomp('/')}/embeddings")
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        request = Net::HTTP::Post.new(uri)
        request["Authorization"] = "Bearer #{api_key}"
        request["Content-Type"] = "application/json"
        request.body = payload.to_json
        response = http.request(request)
        JSON.parse(response.body)
      end

      def extract_vector(body)
        data = body.is_a?(String) ? JSON.parse(body) : body
        vector = data.dig("data", 0, "embedding") || data.dig(:data, 0, :embedding)
        Array(vector).map(&:to_f)
      end
    end
  end
end
