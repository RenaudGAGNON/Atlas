# frozen_string_literal: true

require "json"

module Atlas
  module Gateway
    class MissionStatusBus
      CHANNEL_TEMPLATE = "atlas:%<profile>s:mission:status"

      def initialize(redis_url: ENV.fetch("REDIS_URL", nil), profile: ENV.fetch("ATLAS_PROFILE", "default"))
        @profile = profile
        @backend = build_backend(redis_url)
      end

      def channel
        format(CHANNEL_TEMPLATE, profile: @profile)
      end

      def publish(mission_id:, status:, channel_id:, summary: nil)
        payload = {
          mission_id: mission_id,
          status: status.to_s,
          channel_id: channel_id,
          summary: summary
        }.compact
        @backend.publish(channel: channel, message: payload)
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
        end

        attr_reader :messages

        def publish(channel:, message:)
          @messages << { channel: channel, message: message }
          @handlers.each { |handler| handler.call(message) }
          @messages.size
        end

        def subscribe(channel:, &block)
          @handlers << block
        end
      end

      class RedisBackend
        def initialize(url:)
          require "redis"
          @url = url
        end

        def publish(channel:, message:)
          Redis.new(url: @url).publish(channel, message.to_json)
        end

        def subscribe(channel:, &block)
          Thread.new do
            Redis.new(url: @url).subscribe(channel) do |on|
              on.message do |_ch, raw|
                block.call(JSON.parse(raw, symbolize_names: true))
              end
            end
          end
        end
      end
    end
  end
end
