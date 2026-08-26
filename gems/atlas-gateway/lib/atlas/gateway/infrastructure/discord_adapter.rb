# frozen_string_literal: true

require "securerandom"

module Atlas
  module Gateway
    class DiscordAdapter
      include Atlas::Ports::ChannelAdapter

      attr_reader :bridge, :config

      def initialize(config:, config_root: Dir.pwd, bridge: nil, worker_script: nil, on_message: nil, on_exit: nil)
        @config = config
        @config_root = config_root
        @on_message = on_message
        @on_exit = on_exit
        @bridge = bridge || build_bridge(worker_script)
        @inbound_queue = Queue.new
        @ready = false
      end

      def start
        wire_callbacks
        @bridge.start
      end

      def stop
        @bridge.stop
      end

      def send_message(channel_id:, content:, message_id: nil)
        message_id ||= SecureRandom.uuid
        bridge.send(
          ProtocolMessage.new(
            type: "send_message",
            payload: { channel_id: channel_id, content: content, message_id: message_id }
          )
        )
        message_id
      end

      def edit_message(channel_id:, message_id:, content:)
        bridge.send(
          ProtocolMessage.new(
            type: "edit_message",
            payload: { channel_id: channel_id, message_id: message_id, content: content }
          )
        )
      end

      def reply(channel_id:, content:, reference_message_id: nil)
        bridge.send(
          ProtocolMessage.new(
            type: "reply",
            payload: { channel_id: channel_id, content: content, reference_message_id: reference_message_id }.compact
          )
        )
      end

      def read_event(timeout: nil)
        if timeout
          @inbound_queue.pop(timeout: timeout)
        else
          @inbound_queue.pop
        end
      end

      def ready?
        @ready
      end

      def restart_count
        bridge.restart_count
      end

      private

      def build_bridge(worker_script)
        script = resolve_worker_script(worker_script)
        token_env = config.token_env
        token = ENV.fetch(token_env, nil)
        raise Error, "missing #{token_env} environment variable" if token.nil? || token.empty?

        env = ENV.to_h.merge(
          token_env => token,
          "DISCORD_WORKER_MODE" => "live",
          "BUNDLE_GEMFILE" => ENV.fetch("BUNDLE_GEMFILE", File.expand_path("Gemfile", @config_root))
        )
        command = [RbConfig.ruby, "-r", "bundler/setup", script]

        SubprocessBridge.new(
          command: command,
          env: env,
          max_restarts: 3,
          on_message: method(:enqueue_inbound),
          on_exit: method(:handle_worker_exit)
        )
      end

      def resolve_worker_script(override)
        relative = override || config.worker_script
        path = File.expand_path(relative, @config_root)
        raise Error, "discord worker script not found: #{path}" unless File.file?(path)

        path
      end

      def wire_callbacks
        return if @callbacks_wired

        @bridge.instance_variable_set(:@on_message, @on_message || method(:enqueue_inbound))
        @bridge.instance_variable_set(:@on_exit, @on_exit || method(:handle_worker_exit))
        @callbacks_wired = true
      end

      def enqueue_inbound(message)
        @ready = true if message.type == "ready"
        @inbound_queue << message
      end

      def handle_worker_exit(_status, _bridge)
        @inbound_queue << ProtocolMessage.new(type: "worker_exit", payload: {})
      end
    end
  end
end
