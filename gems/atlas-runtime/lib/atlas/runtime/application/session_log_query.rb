# frozen_string_literal: true

require "json"

module Atlas
  module Runtime
    # Reads SessionLogRecorded rows from the event store (EPIC-45).
    class SessionLogQuery
      include Atlas::Types::ResultMixin

      def initialize(event_store:)
        @event_store = event_store
      end

      def call(session_id:, source: nil)
        sid = session_id.to_s
        return failure(Atlas::Types::ValidationError.new("session_id required")) if sid.empty?

        rows = @event_store.stream(session_id: sid)
        records = rows.filter_map { |row| record_from(row) }
        if source && !source.to_s.empty?
          needle = source.to_s
          records = records.select do |r|
            src = r[:source].to_s
            src == needle || src.start_with?("#{needle}:") || src.start_with?(needle)
          end
        end

        success(
          session_id: sid,
          count: records.length,
          records: records
        )
      end

      # Project log records into OpenAI-style messages (DSH derive_messages).
      def derive_messages(session_id:)
        result = call(session_id: session_id)
        return result if result.failure?

        messages = []
        result.value![:records].each do |rec|
          case rec[:source].to_s
          when "system_prompt"
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "system", content: content.to_s } if content
          when "user"
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "user", content: content.to_s } if content
          when "assistant", /\Aassistant/
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "assistant", content: content.to_s } if content
          when /\Atool:/
            messages << {
              role: "tool",
              name: rec[:source].to_s.delete_prefix("tool:"),
              content: JSON.generate(rec[:payload] || {})
            }
          end
        end
        success(session_id: session_id, messages: messages)
      end

      private

      def record_from(row)
        return nil unless row[:kind].to_s == "SessionLogRecorded"

        payload = parse_payload(row[:payload])
        {
          id: row[:id],
          seq: (payload[:seq] || payload["seq"] || row[:id]).to_i,
          source: (payload[:source] || payload["source"]).to_s,
          turn_id: row[:turn_id],
          payload: nested_payload(payload),
          parent_span_id: payload[:parent_span_id] || payload["parent_span_id"],
          time: row[:occurred_at],
          occurred_at: row[:occurred_at]
        }
      end

      def nested_payload(payload)
        inner = payload[:payload] || payload["payload"] || {}
        case inner
        when Hash then inner.transform_keys(&:to_sym)
        else {}
        end
      end

      def parse_payload(payload)
        case payload
        when String then JSON.parse(payload, symbolize_names: true)
        when Hash then payload.transform_keys(&:to_sym)
        else {}
        end
      rescue StandardError
        {}
      end
    end
  end
end
