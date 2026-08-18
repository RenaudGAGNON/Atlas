# frozen_string_literal: true

module Atlas
  module Validator
    class RedisReloadPublisher
      CHANNEL_TEMPLATE = "atlas:%<profile>s:reload:%<kind>s"

      def initialize(redis_url: ENV.fetch("REDIS_URL", nil), profile: ENV.fetch("ATLAS_PROFILE", "default"))
        @profile = profile
        @backend = build_backend(redis_url)
      end

      def publish(kind:)
        channel = format(CHANNEL_TEMPLATE, profile: @profile, kind: kind.to_s)
        @backend.publish(channel: channel, message: { kind: kind.to_s, at: Time.now.utc.iso8601 })
      end

      private

      def build_backend(redis_url)
        if redis_url && !redis_url.to_s.strip.empty?
          RedisBackend.new(url: redis_url)
        else
          InMemoryBackend.new
        end
      end

      class InMemoryBackend
        def initialize
          @messages = []
        end

        def publish(channel:, message:)
          @messages << { channel: channel, message: message }
          @messages.size
        end

        attr_reader :messages
      end

      class RedisBackend
        def initialize(url:)
          require "redis"
          @redis = Redis.new(url: url)
        rescue LoadError
          raise Error, "redis gem required when REDIS_URL is set"
        end

        def publish(channel:, message:)
          @redis.publish(channel, message.to_json)
        end
      end
    end
  end
end
