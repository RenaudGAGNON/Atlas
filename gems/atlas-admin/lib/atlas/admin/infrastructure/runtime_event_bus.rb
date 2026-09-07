# frozen_string_literal: true

require "json"

module Atlas
  module Admin
    # Redis or in-memory fan-out for runtime event notifications (SSE).
    class RuntimeEventBus
      CHANNEL_TEMPLATE = "atlas:%<profile>s:runtime.events"

      def initialize(redis_url: ENV.fetch("REDIS_URL", nil), profile: ENV.fetch("ATLAS_PROFILE", "default"))
        @profile = profile
        @backend = build_backend(redis_url)
      end

      def channel
        format(CHANNEL_TEMPLATE, profile: @profile)
      end

      def publish(session_id:, rows: [])
        payload = {
          session_id: session_id,
          count: rows.size,
          last_id: rows.map { |r| r[:id] }.compact.max,
          kinds: rows.map { |r| r[:kind] }.uniq
        }
        @backend.publish(channel: channel, message: payload)
      end

      def publish_rows(rows)
        rows.group_by { |r| r[:session_id] }.each do |session_id, group|
          publish(session_id: session_id, rows: group)
        end
      end

      def subscribe(&block)
        @backend.subscribe(channel: channel, &block)
      end

      private

      def build_backend(redis_url)
        if redis_url && !redis_url.to_s.strip.empty?
          RedisBackend.new(url: redis_url)
        else
          InMemoryBackend.new
        end
      rescue LoadError
        InMemoryBackend.new
      end

      class InMemoryBackend
        def initialize
          @handlers = []
          @messages = []
          @mutex = Mutex.new
        end

        attr_reader :messages

        def publish(channel:, message:)
          @mutex.synchronize do
            @messages << { channel: channel, message: message }
            @handlers.each { |handler| handler.call(message) }
          end
          @messages.size
        end

        def subscribe(channel:, &block)
          @mutex.synchronize { @handlers << block }
        end
      end

      class RedisBackend
        def initialize(url:)
          require "redis"
          @url = url
        end

        def publish(channel:, message:)
          Redis.new(url: @url).publish(channel, message.to_json)
        rescue StandardError => e
          # Fan-out is best-effort — never fail a chat/runtime turn when Redis is down.
          warn "[atlas-admin] runtime event publish failed: #{e.class}: #{e.message}"
          nil
        end

        def subscribe(channel:, &block)
          Thread.new do
            Redis.new(url: @url).subscribe(channel) do |on|
              on.message do |_ch, raw|
                block.call(JSON.parse(raw, symbolize_names: true))
              end
            end
          rescue StandardError => e
            warn "[atlas-admin] runtime event subscribe failed: #{e.class}: #{e.message}"
          end
        end
      end
    end
  end
end
