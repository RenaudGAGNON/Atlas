# frozen_string_literal: true

require "json"
require "net/http"
require "securerandom"
require "uri"

module Atlas
  module Runtime
    # OpenAI-compatible Chat Completions adapter. Used when OPENAI_API_KEY is set.
    class OpenaiProvider
      include Atlas::Ports::LlmProvider

      DEFAULT_BASE_URL = "https://api.openai.com/v1"

      def initialize(
        api_key: ENV.fetch("OPENAI_API_KEY", nil),
        base_url: DEFAULT_BASE_URL,
        transport: nil,
        extra_headers: {}
      )
        @api_key = api_key
        @base_url = base_url
        @transport = transport
        @extra_headers = extra_headers || {}
        @active_requests = {}
      end

      def complete(messages:, model:, tools: [], stream: true, &on_delta)
        request_id = SecureRandom.uuid
        @active_requests[request_id] = true
        guarded = wrap_delta(request_id, on_delta)
        guarded.call({ type: :request_id, request_id: request_id })

        if @api_key.nil? || @api_key.empty?
          return offline_stub(model: model, request_id: request_id, &guarded) if ProviderFactory.dev_mock?

          raise Atlas::Runtime::Error, "LLM API key missing for provider #{@base_url}"
        end

        payload = {
          model: model,
          messages: openai_messages(messages),
          stream: stream
        }
        payload[:stream_options] = { include_usage: true } if stream
        unless Array(tools).empty?
          payload[:tools] = openai_tools(tools)
          # OpenAI / OpenRouter: allow N tool_calls in one assistant message (EPIC-44).
          payload[:parallel_tool_calls] = true
        end

        result = invoke_transport(payload, stream, request_id, &guarded)
        raise InterruptTurnError, "stream cancelled" unless stream_active?(request_id)

        result.merge(request_id: result[:request_id] || request_id)
      ensure
        @active_requests.delete(request_id) if request_id
      end

      def cancel(request_id:)
        if request_id
          @active_requests.delete(request_id)
        else
          @active_requests.clear
        end
      end

      private

      def transport
        @transport || default_transport
      end

      def default_transport
        if AsyncHttpTransport.available?
          registry = @active_requests
          AsyncHttpTransport.new(cancel_registry: registry).method(:call)
        else
          method(:http_transport)
        end
      end

      def wrap_delta(request_id, on_delta)
        lambda do |delta|
          raise InterruptTurnError, "stream cancelled" unless stream_active?(request_id)

          on_delta&.call(delta)
        end
      end

      def stream_active?(request_id)
        @active_requests[request_id]
      end

      def invoke_transport(payload, stream, request_id, &)
        transport.call(
          payload: payload,
          stream: stream,
          api_key: @api_key,
          base_url: @base_url,
          request_id: request_id,
          extra_headers: @extra_headers,
          &
        )
      end

      def offline_stub(model:, request_id:, &)
        content = "offline stub for #{model}"
        yield({ type: :content, text: content }) if block_given?
        { content: content, tool_calls: [], request_id: request_id }
      end

      def openai_messages(messages)
        Array(messages).map do |message|
          role = (message[:role] || message["role"]).to_s
          content = message[:content] || message["content"]
          { role: role, content: content.to_s }
        end
      end

      def openai_tools(tools)
        Array(tools).map do |tool|
          fn = tool[:function] || tool["function"] || {}
          name = tool[:name] || tool["name"] || fn[:name] || fn["name"]
          description = tool[:description] || tool["description"] || fn[:description] || fn["description"] || ""
          parameters = tool[:parameters] || tool["parameters"] || fn[:parameters] || fn["parameters"] ||
                       { type: "object", properties: {} }
          {
            type: "function",
            function: { name: name, description: description, parameters: parameters }
          }
        end
      end

      def http_transport(payload:, stream:, api_key:, base_url:, request_id: nil, extra_headers: {}, &on_delta)
        uri = URI.parse("#{base_url.to_s.chomp('/')}/chat/completions")
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"

        request = Net::HTTP::Post.new(uri)
        request["Authorization"] = "Bearer #{api_key}"
        request["Content-Type"] = "application/json"
        Array(extra_headers).each { |key, value| request[key.to_s] = value.to_s }
        request.body = payload.to_json

        if stream
          parse_sse_response(http, request, request_id: request_id, &on_delta)
        else
          parse_json_response(http.request(request), &on_delta)
        end
      end

      def parse_json_response(response, &on_delta)
        unless response.is_a?(Net::HTTPSuccess)
          raise Atlas::Runtime::Error, "OpenAI HTTP #{response.code}: #{response.body}"
        end

        body = JSON.parse(response.body)
        message = body.dig("choices", 0, "message") || {}
        content = message["content"].to_s
        tool_calls = Array(message["tool_calls"]).map { |call| normalize_tool_call(call) }
        on_delta&.call({ type: :content, text: content }) unless content.empty?
        { content: content, tool_calls: tool_calls, usage: body["usage"] }
      end

      def parse_sse_response(http, request, request_id: nil, &on_delta)
        parser = SseToolCallParser.new

        http.request(request) do |response|
          unless response.is_a?(Net::HTTPSuccess)
            raise Atlas::Runtime::Error, "OpenAI HTTP #{response.code}: #{response.body}"
          end

          buffer = +""
          response.read_body do |chunk|
            raise InterruptTurnError, "stream cancelled" if request_id && !stream_active?(request_id)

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
