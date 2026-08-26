# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Memory
    class HindsightAdapter
      include Atlas::Ports::MemoryProvider

      TIMEOUT = 2

      def initialize(url:, fallback:, http: nil, logger: nil)
        @url = url.to_s.chomp("/")
        @fallback = fallback
        @http = http
        @logger = logger || ->(_level, _msg) {}
      end

      def retain(context:)
        post("/retain", context) || @fallback.retain(**normalize_store_args(context))
      end

      def recall(query:)
        hits = get("/recall", query: query) || @fallback.recall(**normalize_recall_args(query))
        Array(hits)
      end

      def reflect(job:)
        result = post("/reflect", job)
        return result if result

        if ENV["ATLAS_REQUIRE_LLM"] == "1" || !@url.empty?
          @logger.call(:warn, "hindsight reflect unavailable")
          return { reflected: false, error: "hindsight_unavailable" }
        end

        { reflected: false, delegated: true }
      end

      private

      def post(path, body)
        return nil if @url.empty?

        uri = URI("#{@url}#{path}")
        request = Net::HTTP::Post.new(uri)
        request["Content-Type"] = "application/json"
        request.body = JSON.generate(body)

        response = http_client.request(uri, request)
        return nil unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body, symbolize_names: true)
      rescue StandardError => e
        @logger.call(:warn, "hindsight #{path} failed: #{e.message}")
        nil
      end

      def get(path, query:)
        return nil if @url.empty?

        uri = URI("#{@url}#{path}")
        uri.query = URI.encode_www_form(query: query.is_a?(Hash) ? query[:text] || query["text"] : query.to_s)
        request = Net::HTTP::Get.new(uri)

        response = http_client.request(uri, request)
        return nil unless response.is_a?(Net::HTTPSuccess)

        body = JSON.parse(response.body, symbolize_names: true)
        body[:hits] || body
      rescue StandardError => e
        @logger.call(:warn, "hindsight #{path} failed: #{e.message}")
        nil
      end

      def http_client
        @http || HttpClient.new(timeout: TIMEOUT)
      end

      def normalize_store_args(context)
        ctx = context.is_a?(Hash) ? context : {}
        {
          content: ctx[:content] || ctx["content"],
          scope: ctx[:scope] || ctx["scope"] || "project:default",
          cognitive_type: ctx[:cognitive_type] || ctx["cognitive_type"] || :semantic,
          metadata: ctx[:metadata] || ctx["metadata"] || {}
        }
      end

      def normalize_recall_args(query)
        q = query.is_a?(Hash) ? query : { text: query.to_s }
        {
          query: q[:text] || q["text"] || q[:query] || q["query"] || "",
          scope: q[:scope] || q["scope"] || "project:default",
          limit: q[:limit] || q["limit"] || 10
        }
      end

      class HttpClient
        def initialize(timeout:)
          @timeout = timeout
        end

        def request(uri, request)
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: @timeout,
                                              read_timeout: @timeout) do |http|
            http.request(request)
          end
        end
      end
    end
  end
end
