# frozen_string_literal: true

require "json"

module Atlas
  module Swarm
    class MessageBus
      CHANNEL_PREFIX = "atlas:swarm:"

      def initialize(redis_url: ENV.fetch("REDIS_URL", nil))
        @backend = build_backend(redis_url)
      end

      def channel_for(mission_id)
        "#{CHANNEL_PREFIX}#{mission_id}"
      end

      def redis?
        @backend.is_a?(RedisBackend)
      end

      def publish(mission_id:, event:, payload: {})
        message = { event: event.to_s, mission_id: mission_id.to_s }.merge(payload)
        @backend.publish(channel: channel_for(mission_id), message: message)
      rescue StandardError
        nil
      end

      def backend_name
        redis? ? "redis" : "in_memory"
      end

      attr_reader :backend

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
          @messages = []
        end

        attr_reader :messages

        def publish(channel:, message:)
          @messages << { channel: channel, message: message }
          @messages.size
        end
      end

      class RedisBackend
        def initialize(url:)
          require "redis"
          @redis = Redis.new(url: url)
        end

        def publish(channel:, message:)
          @redis.publish(channel, JSON.generate(message))
        end
      end
    end
  end
end
