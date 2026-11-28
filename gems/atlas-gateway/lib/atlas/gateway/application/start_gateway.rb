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
        mission_status_bus: nil,
        inbound_audio: nil,
        inbound_image: nil
      )
        @adapter = adapter
        @handle_message = handle_message
        @handle_slash_command = handle_slash_command
        @handle_mission_notify = handle_mission_notify
        @slash_registrar = slash_registrar
        @mission_status_bus = mission_status_bus
        @inbound_audio = inbound_audio
        @inbound_image = inbound_image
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
          schedule { dispatch_message(event) }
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

      def dispatch_message(event)
        args = message_args(event)
        @handle_message.call(**args)
      rescue StandardError => e
        channel_id = event.payload[:channel_id]
        message_id = event.payload[:message_id]
        warn "[atlas-gateway] message dispatch failed: #{e.class}: #{e.message}"
        @adapter.reply(
          channel_id: channel_id,
          content: "Error: #{e.message}",
          reference_message_id: message_id
        )
      end

      def message_args(event)
        content = resolve_content(event)
        {
          user_id: event.payload[:user_id],
          channel_id: event.payload[:channel_id],
          content: content,
          message_id: event.payload[:message_id],
          in_thread: truthy?(event.payload[:in_thread]),
          is_dm: truthy?(event.payload[:is_dm]),
          parent_channel_id: event.payload[:parent_channel_id]
        }
      end

      def resolve_content(event)
        content = event.payload[:content].to_s
        attachments = Array(event.payload[:attachments])
        return content if attachments.empty?

        has_audio = attachments.any? do |item|
          AudioAttachment.from_h(item).audio?
        end
        has_image = attachments.any? do |item|
          ImageAttachment.from_h(item).image?
        end

        text = content

        if has_image
          if @inbound_image
            text = resolve_images(text, attachments, event)
          elsif text.strip.empty? && !has_audio
            raise Atlas::Types::ValidationError,
                  "image attachment received but vision is disabled (enable gateway.discord.vision)"
          end
        end

        if has_audio
          if @inbound_audio
            text = resolve_audio(text, attachments, event)
          elsif text.strip.empty?
            raise Atlas::Types::ValidationError,
                  "audio attachment received but STT is disabled (enable gateway.discord.stt)"
          end
        end

        if text.strip.empty?
          raise Atlas::Types::ValidationError, "empty content after attachment resolution"
        end

        text
      end

      def resolve_images(content, attachments, event)
        result = @inbound_image.call(content: content, attachments: attachments)
        raise result.failure if result.failure?

        text = result.value!.to_s
        warn "[atlas-gateway] vision caption len=#{text.length} for user=#{event.payload[:user_id]}"
        text
      end

      def resolve_audio(content, attachments, event)
        result = @inbound_audio.call(content: content, attachments: attachments)
        raise result.failure if result.failure?

        text = result.value!.to_s
        warn "[atlas-gateway] STT transcript len=#{text.length} for user=#{event.payload[:user_id]}"
        text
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

      def truthy?(value)
        value == true || value.to_s == "true" || value.to_s == "1"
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
