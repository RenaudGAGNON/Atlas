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

      def initialize(api_key: ENV.fetch("OPENAI_API_KEY", nil), base_url: DEFAULT_BASE_URL, transport: nil)
        @api_key = api_key
        @base_url = base_url
        @transport = transport
        @active_requests = {}
      end

      def complete(messages:, model:, tools: [], stream: true, &on_delta)
        request_id = SecureRandom.uuid
        @active_requests[request_id] = true
        guarded = wrap_delta(request_id, on_delta)
        guarded.call({ type: :request_id, request_id: request_id })

        return offline_stub(model: model, request_id: request_id, &guarded) if @api_key.nil? || @api_key.empty?

        payload = {
          model: model,
          messages: openai_messages(messages),
          stream: stream
        }
        payload[:tools] = openai_tools(tools) unless Array(tools).empty?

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
        @transport || method(:http_transport)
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
        if @transport
          @transport.call(payload: payload, stream: stream, api_key: @api_key, base_url: @base_url, &)
        else
          http_transport(
            payload: payload,
            stream: stream,
            api_key: @api_key,
            base_url: @base_url,
            request_id: request_id,
            &
          )
        end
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
          name = tool[:name] || tool["name"] || tool[:function]&.[](:name)
          description = tool[:description] || tool["description"] || ""
          parameters = tool[:parameters] || tool["parameters"] || { type: "object", properties: {} }
          {
            type: "function",
            function: { name: name, description: description, parameters: parameters }
          }
        end
      end

      def http_transport(payload:, stream:, api_key:, base_url:, request_id: nil, &on_delta)
        uri = URI.parse("#{base_url.to_s.chomp('/')}/chat/completions")
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"

        request = Net::HTTP::Post.new(uri)
        request["Authorization"] = "Bearer #{api_key}"
        request["Content-Type"] = "application/json"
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
        { content: content, tool_calls: tool_calls }
      end

      def parse_sse_response(http, request, request_id: nil, &on_delta)
        content = +""
        tool_calls = []
        buffer = +""

        http.request(request) do |response|
          unless response.is_a?(Net::HTTPSuccess)
            raise Atlas::Runtime::Error, "OpenAI HTTP #{response.code}: #{response.body}"
          end

          response.read_body do |chunk|
            raise InterruptTurnError, "stream cancelled" if request_id && !stream_active?(request_id)

            buffer << chunk
            while (line_end = buffer.index("\n"))
              line = buffer.slice!(0, line_end + 1).strip
              next if line.empty? || line.start_with?(":")
              next unless line.start_with?("data:")

              data = line.delete_prefix("data:").strip
              break if data == "[DONE]"

              delta = JSON.parse(data)
              piece = delta.dig("choices", 0, "delta") || {}
              text = piece["content"].to_s
              unless text.empty?
                content << text
                on_delta&.call({ type: :content, text: text })
              end
              Array(piece["tool_calls"]).each do |call|
                tool_calls << normalize_tool_call(call)
                on_delta&.call(delta)
              end
            end
          end
        end

        { content: content, tool_calls: tool_calls }
      end

      def normalize_tool_call(call)
        fn = call["function"] || call[:function] || {}
        {
          id: call["id"] || call[:id],
          name: fn["name"] || fn[:name],
          arguments: fn["arguments"] || fn[:arguments] || "{}"
        }
      end
    end
  end
end
