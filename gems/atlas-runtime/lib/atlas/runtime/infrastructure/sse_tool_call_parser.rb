# frozen_string_literal: true

require "json"

module Atlas
  module Runtime
    class SseToolCallParser
      attr_reader :request_id, :usage

      def initialize
        @request_id = nil
        @content_parts = []
        @tool_calls = {}
        @usage = nil
      end

      def feed(chunk)
        case chunk
        when Hash
          parse_hash_chunk(chunk)
        when String
          parse_sse_line(chunk)
        end
      end

      def content
        @content_parts.join
      end

      def tool_calls
        @tool_calls.sort_by { |index, _| index }.map { |_, call| finalize_call(call) }
      end

      private

      def parse_sse_line(line)
        return if line.strip.empty?
        return unless line.start_with?("data:")

        payload = line.delete_prefix("data:").strip
        return if payload == "[DONE]"

        parse_hash_chunk(JSON.parse(payload, symbolize_names: true))
      rescue JSON::ParserError
        nil
      end

      def parse_hash_chunk(chunk)
        @request_id ||= chunk[:request_id] || chunk.dig(:meta, :request_id)
        capture_usage!(chunk)

        if chunk[:type] == :content
          @content_parts << chunk[:text].to_s
          return
        end

        choices = chunk[:choices] || chunk.dig(:delta, :choices)
        delta = extract_delta(chunk, choices)
        return unless delta

        merge_content_delta(delta)
        merge_tool_call_deltas(delta[:tool_calls] || [])
      end

      def capture_usage!(chunk)
        raw = chunk[:usage] || chunk["usage"]
        return unless raw.is_a?(Hash)

        @usage = raw
      end

      def extract_delta(chunk, choices)
        return chunk[:delta] if chunk[:delta]
        return unless choices.is_a?(Array)

        choices.first&.dig(:delta)
      end

      def merge_content_delta(delta)
        text = delta[:content]
        @content_parts << text if text
      end

      def merge_tool_call_deltas(deltas)
        deltas.each do |entry|
          index = entry[:index] || 0
          slot = (@tool_calls[index] ||= { id: nil, name: nil, arguments: +"" })
          slot[:id] ||= entry[:id]
          function = entry[:function] || {}
          slot[:name] ||= function[:name]
          slot[:arguments] << function[:arguments].to_s if function[:arguments]
        end
      end

      def finalize_call(call)
        {
          id: call[:id] || SecureRandom.uuid,
          name: call[:name],
          arguments: call[:arguments]
        }
      end
    end
  end
end
