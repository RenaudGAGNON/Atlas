# frozen_string_literal: true

module Atlas
  module Gateway
    class StartGateway
      include Atlas::Types::ResultMixin

      def initialize(
        adapter:,
        handle_message:,
        handle_slash_command:,
        handle_mission_notify: nil,
        slash_registrar: nil,
        mission_status_bus: nil
      )
        @adapter = adapter
        @handle_message = handle_message
        @handle_slash_command = handle_slash_command
        @handle_mission_notify = handle_mission_notify
        @slash_registrar = slash_registrar
        @mission_status_bus = mission_status_bus
        @running = false
      end

      def call
        register_slash_commands
        @running = true
        @adapter.start
        start_mission_status_listener

        Atlas::Runtime::Reactor.run do
          listen_loop
        end

        success(:stopped)
      ensure
        @running = false
        @adapter.stop
      end

      def stop!
        @running = false
      end

      def notify_mission(channel_id:, mission_id:, status:, summary: nil)
        return failure(Atlas::Types::ValidationError.new("mission notify handler missing")) unless @handle_mission_notify

        @handle_mission_notify.call(
          channel_id: channel_id,
          mission_id: mission_id,
          status: status,
          summary: summary
        )
      end

      private

      def listen_loop
        while @running
          event = read_next_event
          break unless @running
          next unless event

          dispatch(event)
        end
      end

      def read_next_event
        if Atlas::Runtime::Reactor.async_available?
          Async do
            @adapter.read_event(timeout: 0.1)
          end.wait
        else
          @adapter.read_event(timeout: 0.1)
        end
      rescue ThreadError
        nil
      end

      def dispatch(event)
        case event.type
        when "message_received"
          warn "[atlas-gateway] DM/message from #{event.payload[:user_id]}: #{event.payload[:content].to_s[0, 80]}"
          schedule { @handle_message.call(**message_args(event)) }
        when "slash_command"
          warn "[atlas-gateway] slash /#{event.payload[:command]} from #{event.payload[:user_id]}"
          schedule { @handle_slash_command.call(**slash_args(event)) }
        when "worker_exit"
          warn "[atlas-gateway] channel worker exited — bridge will respawn if configured"
        when "ready"
          warn "[atlas-gateway] channel ready"
        when "worker_error"
          warn "[atlas-gateway] channel worker error: #{event.payload[:message]}"
        when "mission_notify"
          schedule { notify_mission(**mission_notify_args(event)) }
        end
      end

      def message_args(event)
        {
          user_id: event.payload[:user_id],
          channel_id: event.payload[:channel_id],
          content: event.payload[:content],
          message_id: event.payload[:message_id]
        }
      end

      def slash_args(event)
        {
          user_id: event.payload[:user_id],
          channel_id: event.payload[:channel_id],
          command: event.payload[:command],
          options: event.payload[:options] || {},
          interaction_id: event.payload[:interaction_id]
        }
      end

      def mission_notify_args(event)
        {
          channel_id: event.payload[:channel_id],
          mission_id: event.payload[:mission_id],
          status: event.payload[:status],
          summary: event.payload[:summary]
        }
      end

      def register_slash_commands
        return unless @slash_registrar

        result = @slash_registrar.call
        if result.failure?
          warn "[atlas-gateway] slash command registration failed: #{result.failure.message}"
          return
        end

        payload = result.value! || {}
        return if payload[:skipped]

        names = Array(payload[:names])
        warn "[atlas-gateway] slash commands registered: #{names.join(', ')}" unless names.empty?
      rescue StandardError => e
        warn "[atlas-gateway] slash command registration failed: #{e.message}"
      end

      def start_mission_status_listener
        channel_id = ENV["DISCORD_NOTIFY_CHANNEL"]
        return if channel_id.to_s.empty?

        bus = mission_status_bus
        return unless bus

        bus.subscribe do |payload|
          notify_mission(
            channel_id: payload[:channel_id] || channel_id,
            mission_id: payload[:mission_id],
            status: payload[:status],
            summary: payload[:summary]
          )
        end
      end

      def mission_status_bus
        return @mission_status_bus if @mission_status_bus
        return if ENV["REDIS_URL"].to_s.empty?

        @mission_status_bus = MissionStatusBus.new
      end

      def schedule(&block)
        if Atlas::Runtime::Reactor.async_available?
          Async(&block)
        else
          block.call
        end
      end
    end
  end
end

require "async" if Atlas::Runtime::Reactor.async_available?
