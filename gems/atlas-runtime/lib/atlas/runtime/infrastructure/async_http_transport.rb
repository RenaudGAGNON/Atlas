# frozen_string_literal: true

require "json"
require "uri"

module Atlas
  module Runtime
    # Fiber-aware OpenAI-compatible HTTP transport using async-http.
    class AsyncHttpTransport
      def self.available?
        defined?(Async::HTTP::Internet)
      end

      def initialize(cancel_registry: {})
        @cancel_registry = cancel_registry
      end

      def call(payload:, stream:, api_key:, base_url:, request_id: nil, extra_headers: {}, &on_delta)
        raise Atlas::Runtime::Error, "async-http not available" unless self.class.available?

        uri = URI.parse("#{base_url.to_s.chomp('/')}/chat/completions")
        headers = {
          "authorization" => "Bearer #{api_key}",
          "content-type" => "application/json"
        }.merge(normalize_headers(extra_headers))

        Async do
          internet = Async::HTTP::Internet.new
          body = JSON.generate(payload)

          if stream
            stream_response(internet, uri, headers, body, request_id: request_id, &on_delta)
          else
            json_response(internet, uri, headers, body, &on_delta)
          end
        ensure
          internet&.close
        end.wait
      end

      private

      def normalize_headers(extra)
        extra.transform_keys { |k| k.to_s.downcase.tr("_", "-") }
      end

      def stream_response(internet, uri, headers, body, request_id: nil, &on_delta)
        parser = SseToolCallParser.new
        buffer = +""

        internet.post(uri, headers, body) do |response|
          unless response.success?
            body_text = response.read
            raise Atlas::Runtime::Error, "HTTP #{response.status}: #{body_text}"
          end

          response.body.each do |chunk|
            raise InterruptTurnError, "stream cancelled" if request_id && !active?(request_id)

            buffer << chunk
            while (line_end = buffer.index("\n"))
              line = buffer.slice!(0, line_end + 1).strip
              next if line.empty? || line.start_with?(":")
              next unless line.start_with?("data:")

              data = line.delete_prefix("data:").strip
              break if data == "[DONE]"

              piece = JSON.parse(data, symbolize_names: true)
              delta = piece.dig(:choices, 0, :delta) || {}
              text = delta[:content].to_s
              on_delta&.call({ type: :content, text: text }) unless text.empty?
              on_delta&.call(piece) if delta[:tool_calls]
              parser.feed(piece)
            end
          end
        end

        {
          content: parser.content,
          tool_calls: parser.tool_calls.map { |call| normalize_tool_call(call) },
          usage: parser.usage
        }
      end

      def json_response(internet, uri, headers, body, &on_delta)
        response = internet.post(uri, headers, body)
        unless response.success?
          raise Atlas::Runtime::Error, "HTTP #{response.status}: #{response.read}"
        end

        parsed = JSON.parse(response.read)
        message = parsed.dig("choices", 0, "message") || {}
        content = message["content"].to_s
        tool_calls = Array(message["tool_calls"]).map { |call| normalize_tool_call(call) }
        on_delta&.call({ type: :content, text: content }) unless content.empty?
        { content: content, tool_calls: tool_calls, usage: parsed["usage"] }
      end

      def active?(request_id)
        registry = @cancel_registry
        return true if registry.empty?

        registry[request_id]
      end

      def normalize_tool_call(call)
        fn = call["function"] || call[:function] || {}
        {
          id: call["id"] || call[:id],
          name: fn["name"] || fn[:name] || call["name"] || call[:name],
          arguments: fn["arguments"] || fn[:arguments] || call["arguments"] || call[:arguments] || "{}"
        }
      end
    end
  end
end

require "async/http" if defined?(Async)
