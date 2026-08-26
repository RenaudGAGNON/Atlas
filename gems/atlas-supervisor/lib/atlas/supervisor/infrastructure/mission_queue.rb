# frozen_string_literal: true

require "securerandom"

module Atlas
  module Supervisor
    class MissionQueue
      include Atlas::Types::ResultMixin

      def initialize(db, max_concurrent: nil)
        @db = db
        @max = (max_concurrent || ENV.fetch("ATLAS_MAX_CONCURRENT_MISSIONS", "2")).to_i
        @max = 1 if @max < 1
        @semaphore = Async::Semaphore.new(@max) if async_available?
        @mutex = Mutex.new
        @running = 0
        migrate!
      end

      def enqueue(kind:, payload:, &block)
        position = next_position
        job_id = SecureRandom.uuid
        @db[:mission_queue].insert(
          id: job_id,
          kind: kind.to_s,
          payload: encode_json(payload),
          status: "queued",
          position: position,
          enqueued_at: Time.now.utc
        )

        if async_available?
          Async do
            @semaphore.async do
              run_job(job_id, &block)
            end.wait
          end.wait
        else
          run_job(job_id, &block)
        end
      end

      def queue_depth
        @db[:mission_queue].where(status: "queued").count
      end

      private

      def run_job(job_id, &block)
        mark_running!(job_id)
        result = block.call
        mark_done!(job_id)
        result
      rescue StandardError => e
        mark_failed!(job_id, e.message)
        raise
      end

      def next_position
        (@db[:mission_queue].where(status: "queued").max(:position) || 0) + 1
      end

      def mark_running!(job_id)
        @db[:mission_queue].where(id: job_id).update(status: "running", started_at: Time.now.utc)
      end

      def mark_done!(job_id)
        @db[:mission_queue].where(id: job_id).update(status: "done", finished_at: Time.now.utc)
      end

      def mark_failed!(job_id, message)
        @db[:mission_queue].where(id: job_id).update(
          status: "failed",
          error: message.to_s,
          finished_at: Time.now.utc
        )
      end

      def migrate!
        json_type = @db.database_type == :postgres ? :jsonb : :json
        @db.create_table?(:mission_queue) do
          String :id, primary_key: true, size: 36
          String :kind, null: false
          column :payload, json_type, null: false, default: "{}"
          String :status, null: false, default: "queued"
          Integer :position, null: false, default: 0
          String :error, text: true
          DateTime :enqueued_at, null: false
          DateTime :started_at
          DateTime :finished_at
        end
      end

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def async_available?
        defined?(Async) && Atlas::Runtime::Reactor.async_available?
      end
    end
  end
end

require "async" if defined?(Async)
require "json"
