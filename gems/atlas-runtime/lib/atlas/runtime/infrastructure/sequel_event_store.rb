# frozen_string_literal: true

require "sequel"

module Atlas
  module Runtime
    class SequelEventStore
      TABLE = :runtime_events

      def initialize(db)
        @db = db
        @buffer = []
        @mutex = Mutex.new
      end

      def append(event)
        row = build_row(event)
        @mutex.synchronize do
          @buffer << row
          flush_if_needed
        end
        row
      end

      def flush!
        @mutex.synchronize do
          return if @buffer.empty?

          rows = @buffer.dup
          @buffer.clear
          @db[TABLE].multi_insert(rows)
        end
      end

      def stream(session_id:, after_id: 0)
        @db[TABLE]
          .where(session_id: session_id)
          .where(Sequel.lit("id > ?", after_id))
          .order(:occurred_at, :id)
          .all
      end

      def publish_domain_event(event)
        append(wrap_domain_event(event))
      end

      private

      def build_row(event)
        {
          session_id: event.session_id,
          turn_id: event.respond_to?(:turn_id) ? event.turn_id : event.session_id,
          kind: event.class.event_name,
          payload: encode_payload(event.to_h),
          occurred_at: event.occurred_at
        }
      end

      def encode_payload(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def wrap_domain_event(event)
        DomainEventWrapper.new(event)
      end

      def flush_if_needed
        return unless @buffer.size >= 10

        flush!
      end

      # Adapts atlas-events domain events to the runtime_events schema.
      class DomainEventWrapper
        def initialize(event)
          @event = event
        end

        def session_id
          @event.session_id
        end

        def turn_id
          @event.event_id
        end

        def self.event_name
          "DomainEvent"
        end

        def to_h
          @event.to_h.merge("_type" => @event.class.event_name)
        end

        def occurred_at
          @event.occurred_at
        end
      end
    end
  end
end
