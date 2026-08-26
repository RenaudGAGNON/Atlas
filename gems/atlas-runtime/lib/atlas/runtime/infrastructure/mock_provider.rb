# frozen_string_literal: true

require "securerandom"

module Atlas
  module Runtime
    class MockProvider
      include Atlas::Ports::LlmProvider

      Response = Data.define(:content, :tool_calls, :request_id, :stream_deltas, :usage)

      attr_accessor :responses, :cancelled_requests, :delta_sleep, :on_first_delta

      def initialize(responses: {}, delta_sleep: 0)
        @responses = responses
        @default_response = Response.new(
          content: "mock assistant reply",
          tool_calls: [],
          request_id: nil,
          stream_deltas: nil,
          usage: nil
        )
        @cancelled_requests = []
        @active = {}
        @mutex = Mutex.new
        @delta_sleep = delta_sleep
        @on_first_delta = nil
      end

      def complete(messages:, model:, tools: [], stream: false, &on_delta)
        request_id = SecureRandom.uuid
        response = resolve_response(messages)
        response = response.call(messages) if response.respond_to?(:call)

        normalized = normalize_response(response, request_id)
        request_id = normalized.request_id || request_id
        mark_active(request_id)

        on_delta&.call({ type: :request_id, request_id: request_id })
        emit_stream(normalized, request_id, &on_delta) if stream && on_delta
        raise InterruptTurnError, "stream cancelled" unless stream_active?(request_id)

        clear_active(request_id)
        build_return(normalized, request_id)
      ensure
        clear_active(request_id) if request_id
      end

      def cancel(request_id:)
        @mutex.synchronize do
          if request_id
            @cancelled_requests << request_id
            @active.delete(request_id)
          else
            @active.each_key { |id| @cancelled_requests << id }
            @active.clear
          end
        end
      end

      def register(key, response = nil, &block)
        @responses[key.to_s] = block || response
      end

      private

      def mark_active(request_id)
        @mutex.synchronize { @active[request_id] = true }
      end

      def clear_active(request_id)
        @mutex.synchronize { @active.delete(request_id) }
      end

      def stream_active?(request_id)
        @mutex.synchronize { @active.key?(request_id) }
      end

      def resolve_response(messages)
        role = extract_role(messages)
        @responses.fetch(role, @default_response)
      end

      def extract_role(messages)
        system = messages.find { |m| m[:role] == :system || m["role"] == "system" }
        return "default" unless system

        content = system[:content] || system["content"]
        content.to_s[/role:\s*(\w+)/, 1] || "default"
      end

      def normalize_response(response, request_id)
        case response
        when Response
          response
        when Hash
          Response.new(
            content: response[:content].to_s,
            tool_calls: Array(response[:tool_calls]),
            request_id: response[:request_id] || request_id,
            stream_deltas: response[:stream_deltas],
            usage: response[:usage] || response["usage"]
          )
        else
          Response.new(content: response.to_s, tool_calls: [], request_id: request_id, stream_deltas: nil, usage: nil)
        end
      end

      def emit_stream(response, request_id, &on_delta)
        deltas = response.stream_deltas || default_stream_deltas(response)
        deltas.each_with_index do |delta, index|
          raise InterruptTurnError, "stream cancelled" unless stream_active?(request_id)

          sleep(@delta_sleep) if @delta_sleep.positive?
          raise InterruptTurnError, "stream cancelled" unless stream_active?(request_id)

          on_delta.call(delta)
          @on_first_delta&.call if index.zero?
        end
      end

      def default_stream_deltas(response)
        if response.tool_calls.any?
          response.tool_calls.flat_map.with_index do |call, index|
            [
              {
                choices: [{
                  delta: {
                    tool_calls: [{
                      index: index,
                      id: call[:id],
                      function: { name: call[:name], arguments: call[:arguments].to_s }
                    }]
                  }
                }]
              }
            ]
          end
        else
          [{ type: :content, text: response.content }]
        end
      end

      def build_return(response, request_id)
        out = {
          content: response.content,
          tool_calls: response.tool_calls,
          request_id: request_id
        }
        out[:usage] = response.usage if response.usage
        out
      end
    end
  end
end
