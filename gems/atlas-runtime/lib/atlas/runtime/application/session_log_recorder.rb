# frozen_string_literal: true

module Atlas
  module Runtime
    # Appends privacy-redacted session log records to the event store (EPIC-45).
    class SessionLogRecorder
      SEQ_KEY = :atlas_session_log_seq

      def initialize(event_store:, privacy_store: nil)
        @event_store = event_store
        @privacy_store = privacy_store
      end

      def append(session_id:, turn_id:, source:, payload:, parent_span_id: nil)
        return nil unless @event_store

        sid = session_id.to_s
        return nil if sid.empty?

        redacted = redact_payload(payload)
        seq = next_seq(sid)
        event = Events::SessionLogRecorded.new(
          session_id: sid,
          turn_id: turn_id.to_s.empty? ? sid : turn_id.to_s,
          seq: seq,
          source: source.to_s,
          payload: deep_stringify_keys(redacted),
          parent_span_id: parent_span_id&.to_s
        )
        @event_store.append(event)
        event
      rescue StandardError
        nil
      end

      def self.from_thread(privacy_store: nil)
        store = Thread.current[:atlas_event_store]
        return nil unless store

        new(event_store: store, privacy_store: privacy_store)
      end

      def self.append_current(source:, payload:, parent_span_id: nil)
        recorder = from_thread
        return nil unless recorder

        session_id = Thread.current[:atlas_session_id] ||
                     SpanContext.current&.trace_id
        turn_id = Thread.current[:atlas_turn_id]
        return nil if session_id.to_s.empty?

        recorder.append(
          session_id: session_id,
          turn_id: turn_id,
          source: source,
          payload: payload,
          parent_span_id: parent_span_id || SpanContext.current&.span_id
        )
      end

      private

      def next_seq(session_id)
        key = SEQ_KEY
        map = Thread.current[key] ||= Hash.new(0)
        map[session_id] += 1
      end

      def redact_payload(payload)
        store = resolve_privacy_store
        return deep_dup(payload) unless store&.enabled?

        redactor = RedactMessages.new(
          rules: store.effective_rules,
          default_replacement: store.default_replacement
        )
        redactor.redact_payload(payload)
      rescue StandardError
        deep_dup(payload)
      end

      def resolve_privacy_store
        return @privacy_store if @privacy_store
        return PreLlmRedaction.default_store if defined?(PreLlmRedaction)

        nil
      end

      def deep_stringify_keys(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), out|
            out[k.to_s] = deep_stringify_keys(v)
          end
        when Array
          value.map { |v| deep_stringify_keys(v) }
        else
          value
        end
      end

      def deep_dup(value)
        case value
        when Hash then value.transform_values { |v| deep_dup(v) }
        when Array then value.map { |v| deep_dup(v) }
        else value
        end
      end
    end
  end
end
