# frozen_string_literal: true

require "sequel"

module Atlas
  module Runtime
    class SequelEventStore
      TABLE = :runtime_events
      HOT_KINDS = %w[SpanRecorded SessionLogRecorded].freeze

      def initialize(db, on_flush: nil, hot_flush: true)
        @db = db
        @buffer = []
        @mutex = Mutex.new
        @on_flush = on_flush
        @hot_flush = hot_flush
      end

      def append(event)
        row = build_row(event)
        @mutex.synchronize do
          @buffer << row
          flush_buffer_locked if @buffer.size >= 10 || hot_event?(row)
        end
        row
      end

      def flush!
        @mutex.synchronize { flush_buffer_locked }
      end

      def stream(session_id:, after_id: 0)
        @db[TABLE]
          .where(session_id: session_id)
          .where(Sequel.lit("id > ?", after_id))
          .order(:occurred_at, :id)
          .all
      end

      # Distinct session ids with activity in [since, until_time].
      def session_ids_between(since:, until_time: Time.now.utc)
        @db[TABLE]
          .where(occurred_at: since..until_time)
          .select(:session_id)
          .distinct
          .map { |row| row[:session_id] }
      end

      def recent_sessions(limit: 50)
        @db[TABLE]
          .select(:session_id)
          .select_append(Sequel.function(:max, :occurred_at).as(:last_at))
          .group(:session_id)
          .order(Sequel.desc(:last_at))
          .limit(limit)
          .all
      end

      def publish_domain_event(event)
        append(wrap_domain_event(event))
      end

      private

      def hot_event?(row)
        return false unless @hot_flush

        HOT_KINDS.include?(row[:kind].to_s)
      end

      def flush_buffer_locked
        return if @buffer.empty?

        rows = @buffer.dup
        @buffer.clear
        @db[TABLE].multi_insert(rows)
        @on_flush&.call(rows)
      end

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
        merged = value.merge(SpanContext.to_h)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(merged)
        else
          merged.to_json
        end
      end

      def wrap_domain_event(event)
        DomainEventWrapper.new(event)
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
