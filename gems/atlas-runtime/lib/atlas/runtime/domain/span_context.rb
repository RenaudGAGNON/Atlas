# frozen_string_literal: true

require "securerandom"

module Atlas
  module Runtime
    class SpanContext
      THREAD_KEY = :atlas_span_context

      Span = Data.define(:trace_id, :span_id, :parent_span_id, :team, :role, :kind)

      def self.current
        Thread.current[THREAD_KEY]
      end

      def self.with(span)
        previous = Thread.current[THREAD_KEY]
        Thread.current[THREAD_KEY] = span
        yield span
      ensure
        Thread.current[THREAD_KEY] = previous
      end

      def self.with_child(kind:, session_id: nil, team: nil, role: nil)
        parent = current
        span = Span.new(
          trace_id: parent&.trace_id || session_id || SecureRandom.uuid,
          span_id: SecureRandom.uuid,
          parent_span_id: parent&.span_id,
          team: team || parent&.team,
          role: role || parent&.role,
          kind: kind.to_s
        )
        with(span) { yield span }
      end

      def self.to_h(span = current)
        return {} unless span

        {
          "trace_id" => span.trace_id,
          "span_id" => span.span_id,
          "parent_span_id" => span.parent_span_id,
          "team" => span.team,
          "role" => span.role,
          "span_kind" => span.kind
        }.compact
      end
    end
  end
end
