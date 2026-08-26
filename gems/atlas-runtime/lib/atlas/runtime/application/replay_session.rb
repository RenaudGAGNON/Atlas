# frozen_string_literal: true

module Atlas
  module Runtime
    class ReplaySession
      include Atlas::Types::ResultMixin

      def initialize(event_store:)
        @event_store = event_store
      end

      def call(session_id:)
        rows = @event_store.stream(session_id: session_id)
        transitions = rows.map do |row|
          payload = parse_payload(row[:payload])
          {
            id: row[:id],
            kind: row[:kind],
            turn_id: row[:turn_id],
            from: payload[:from_state] || payload["from_state"],
            to: payload[:to_state] || payload["to_state"],
            trigger: payload[:trigger] || payload["trigger"],
            at: row[:occurred_at]
          }
        end
        success(session_id: session_id, transitions: transitions, count: transitions.length)
      end

      private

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

require "json"
