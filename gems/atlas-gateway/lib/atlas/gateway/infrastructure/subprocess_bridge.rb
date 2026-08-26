# frozen_string_literal: true

require "open3"

module Atlas
  module Gateway
    class SubprocessBridge
      attr_reader :pid, :restart_count

      def initialize(
        command:,
        env: {},
        on_message: nil,
        on_exit: nil,
        max_restarts: 3,
        restart_delay: 0.05
      )
        @command = command
        @env = env
        @on_message = on_message
        @on_exit = on_exit
        @max_restarts = max_restarts
        @restart_delay = restart_delay
        @restart_count = 0
        @running = false
        @stdin = nil
        @wait_thr = nil
        @reader_thr = nil
        @mutex = Mutex.new
      end

      def start
        @mutex.synchronize do
          spawn_process
          @running = true
        end
      end

      def stop
        @running = false
        write_raw(JsonLineProtocol.encode(type: "shutdown"))
        @mutex.synchronize { cleanup_process }
      end

      def send(message)
        line = message.is_a?(ProtocolMessage) ? JsonLineProtocol.encode(message) : message.to_s
        write_raw(line)
      end

      def alive?
        @wait_thr&.alive?
      end

      private

      def spawn_process
        cleanup_process unless @wait_thr.nil? && @stdin.nil?

        stdin, stdout, stderr, wait_thr = Open3.popen3(@env, *@command)
        @stdin = stdin
        @wait_thr = wait_thr
        @pid = wait_thr.pid

        Thread.new { drain_stderr(stderr) }
        @reader_thr = Thread.new { read_loop(stdout, wait_thr) }
      end

      def drain_stderr(stderr)
        stderr.each_line { |line| warn "[discord_worker] #{line.chomp}" }
      rescue IOError, Errno::EPIPE
        nil
      end

      def read_loop(stdout, wait_thr)
        stdout.each_line do |line|
          message = JsonLineProtocol.decode(line)
          @on_message&.call(message) if message
        rescue Atlas::Gateway::Error => e
          # Non-JSON noise from the worker (e.g. libsodium warning) must not kill IPC.
          warn "[atlas-gateway] ignoring non-protocol stdout: #{e.message}"
        end
      rescue IOError, Errno::EPIPE
        # subprocess closed stdout
      ensure
        status = wait_thr.value
        handle_exit(status)
      end

      def handle_exit(status)
        return unless @running

        @on_exit&.call(status, self)

        return unless @restart_count < @max_restarts

        @restart_count += 1
        sleep(@restart_delay)
        @mutex.synchronize { spawn_process if @running }
      end

      def write_raw(line)
        stdin = @mutex.synchronize { @stdin }
        return unless stdin && !stdin.closed?

        stdin.puts(line)
        stdin.flush
      rescue Errno::EPIPE
        nil
      end

      def cleanup_process
        return unless @wait_thr || @stdin

        @stdin&.close unless @stdin&.closed?
        @wait_thr.kill if @wait_thr&.alive?
        @wait_thr&.join(0.5)
        @reader_thr.join(0.5) if @reader_thr && @reader_thr != Thread.current
        @stdin = nil
        @wait_thr = nil
        @reader_thr = nil
      end
    end
  end
end
