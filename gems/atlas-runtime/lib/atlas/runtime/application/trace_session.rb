# frozen_string_literal: true

require "json"

module Atlas
  module Runtime
    class TraceSession
      include Atlas::Types::ResultMixin

      def initialize(event_store:)
        @event_store = event_store
      end

      def call(session_id:, kind: nil)
        rows = @event_store.stream(session_id: session_id)
        spans = rows.map { |row| span_from(row) }
        spans = spans.select { |s| s[:kind].to_s == kind.to_s } if kind
        success(
          session_id: session_id,
          count: spans.length,
          spans: spans
        )
      end

      private

      def span_from(row)
        payload = parse_payload(row[:payload])
        kind = payload[:kind] || payload["kind"] || payload[:span_kind] || payload["span_kind"] || row[:kind]
        {
          id: row[:id],
          kind: kind,
          turn_id: row[:turn_id],
          trace_id: payload[:trace_id] || payload["trace_id"] || row[:session_id],
          span_id: payload[:span_id] || payload["span_id"],
          parent_span_id: payload[:parent_span_id] || payload["parent_span_id"],
          team: payload[:team] || payload["team"],
          role: payload[:role] || payload["role"],
          duration_ms: payload[:duration_ms] || payload["duration_ms"],
          model: payload[:model] || payload["model"],
          tool_call_count: payload[:tool_call_count] || payload["tool_call_count"],
          tokens_est: payload[:tokens_est] || payload["tokens_est"],
          tool_name: payload[:tool_name] || payload["tool_name"],
          tool_names: payload[:tool_names] || payload["tool_names"],
          tool_successes: payload[:tool_successes] || payload["tool_successes"],
          tool_failures: payload[:tool_failures] || payload["tool_failures"],
          at: row[:occurred_at]
        }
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
