# frozen_string_literal: true

module Atlas
  module Runtime
    class ReloadSubscriber
      CHANNEL_TEMPLATE = "atlas:%<profile>s:reload:%<kind>s"

      def initialize(
        profile: ENV.fetch("ATLAS_PROFILE", "default"),
        redis_url: ENV.fetch("REDIS_URL", nil),
        on_reload: nil
      )
        @profile = profile
        @on_reload = on_reload || ->(_kind) {}
        @pending = []
        @backend = build_backend(redis_url)
      end

      def subscribe(kind: "tools")
        channel = format(CHANNEL_TEMPLATE, profile: @profile, kind: kind)
        @backend.subscribe(channel: channel) do |message|
          @pending << message
        end
      rescue StandardError
        nil
      end

      def drain_between_turns!
        kinds = @pending.map { |m| m[:kind] || m["kind"] }.uniq
        @pending.clear
        kinds.each { |kind| @on_reload.call(kind) }
        kinds
      end

      def enqueue_reload(kind:)
        @pending << { kind: kind.to_s, at: Time.now.utc.iso8601 }
      end

      private

      def build_backend(redis_url)
        if redis_url && !redis_url.to_s.strip.empty?
          RedisBackend.new(url: redis_url)
        else
          InMemoryBackend.new
        end
      rescue LoadError, Atlas::Runtime::Error
        InMemoryBackend.new
      end

      class InMemoryBackend
        def initialize
          @handlers = {}
        end

        def subscribe(channel:, &block)
          @handlers[channel] = block
        end

        def simulate_message(channel:, message:)
          @handlers[channel]&.call(message)
        end
      end

      class RedisBackend
        def initialize(url:)
          require "redis"
          @redis = Redis.new(url: url)
        rescue LoadError
          raise Atlas::Runtime::Error, "redis gem required when REDIS_URL is set"
        end

        def subscribe(channel:)
          Thread.new do
            @redis.subscribe(channel) do |on|
              on.message do |_ch, msg|
                yield JSON.parse(msg, symbolize_names: true)
              end
            end
          end
        end
      end
    end
  end
end

require "json"
