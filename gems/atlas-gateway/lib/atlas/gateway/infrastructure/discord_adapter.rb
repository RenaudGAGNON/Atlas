# frozen_string_literal: true

require "securerandom"

module Atlas
  module Gateway
    class DiscordAdapter
      include Atlas::Ports::ChannelAdapter

      THREAD_WAIT_SECONDS = 15

      attr_reader :bridge, :config

      def initialize(config:, config_root: Dir.pwd, bridge: nil, worker_script: nil, on_message: nil, on_exit: nil, renderer: nil)
        @config = config
        @config_root = config_root
        @on_message = on_message
        @on_exit = on_exit
        @renderer = renderer || DiscordRenderer.new
        @bridge = bridge || build_bridge(worker_script)
        @inbound_queue = Queue.new
        @pending_threads = {}
        @pending_mutex = Mutex.new
        @ready = false
      end

      def start
        wire_callbacks
        @bridge.start
      end

      def stop
        @bridge.stop
      end

      def reply_in_threads?
        @config.respond_to?(:reply_in_threads) ? @config.reply_in_threads != false : true
      end

      def send_message(channel_id:, content:, message_id: nil)
        chunks = @renderer.chunk_content(content)
        first_id = nil
        chunks.each_with_index do |chunk, index|
          id = index.zero? ? (message_id || SecureRandom.uuid) : SecureRandom.uuid
          first_id ||= id
          bridge.send(
            ProtocolMessage.new(
              type: "send_message",
              payload: { channel_id: channel_id, content: chunk, message_id: id }
            )
          )
        end
        first_id
      end

      def edit_message(channel_id:, message_id:, content:)
        bridge.send(
          ProtocolMessage.new(
            type: "edit_message",
            payload: {
              channel_id: channel_id,
              message_id: message_id,
              content: @renderer.truncate_content(content)
            }
          )
        )
      end

      def reply(channel_id:, content:, reference_message_id: nil)
        chunks = @renderer.chunk_content(content)
        chunks.each_with_index do |chunk, index|
          payload = { channel_id: channel_id, content: chunk }
          payload[:reference_message_id] = reference_message_id if index.zero? && reference_message_id
          bridge.send(ProtocolMessage.new(type: "reply", payload: payload))
        end
      end

      # Opens a Discord discussion thread on an existing message. Blocks until the
      # worker responds (or times out). Returns { discord_thread_id:, name: } or nil.
      def start_thread!(channel_id:, message_id:, name:, auto_archive_duration: 1440, request_id: nil)
        return nil unless reply_in_threads?

        request_id = (request_id || SecureRandom.uuid).to_s
        queue = Queue.new
        @pending_mutex.synchronize { @pending_threads[request_id] = queue }

        bridge.send(
          ProtocolMessage.new(
            type: "start_thread",
            payload: {
              request_id: request_id,
              channel_id: channel_id.to_s,
              message_id: message_id.to_s,
              name: DiscordRenderer.thread_title(name),
              auto_archive_duration: auto_archive_duration.to_i
            }
          )
        )

        response = queue.pop(timeout: THREAD_WAIT_SECONDS)
        return nil if response.nil? || response.type == "thread_error"

        {
          discord_thread_id: response.payload[:discord_thread_id].to_s,
          name: response.payload[:name].to_s
        }
      rescue ThreadError
        warn "[atlas-gateway] start_thread timed out (request=#{request_id})"
        nil
      ensure
        @pending_mutex.synchronize { @pending_threads.delete(request_id) }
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
        if %w[thread_created thread_error].include?(message.type)
          request_id = message.payload[:request_id].to_s
          queue = @pending_mutex.synchronize { @pending_threads[request_id] }
          if queue
            queue << message
            return
          end
        end
        @inbound_queue << message
      end

      def handle_worker_exit(_status, _bridge)
        @inbound_queue << ProtocolMessage.new(type: "worker_exit", payload: {})
      end
    end
  end
end
