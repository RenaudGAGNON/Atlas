# frozen_string_literal: true

require "securerandom"

module Atlas
  module Gateway
    # In-memory ChannelAdapter for specs — no Discord subprocess.
    class FakeChannelAdapter
      include Atlas::Ports::ChannelAdapter

      attr_reader :sent, :replies, :started, :stopped

      def initialize
        @queue = Queue.new
        @sent = []
        @replies = []
        @started = false
        @stopped = false
      end

      def start
        @started = true
      end

      def stop
        @stopped = true
      end

      def push_event(type:, payload: {})
        @queue << ProtocolMessage.new(type: type.to_s, payload: payload)
      end

      def read_event(timeout: nil)
        return @queue.pop(true) unless timeout

        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout.to_f
        loop do
          begin
            return @queue.pop(true)
          rescue ThreadError
            return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

            sleep 0.01
          end
        end
      end

      def send_message(channel_id:, content:, message_id: nil)
        message_id ||= SecureRandom.uuid
        @sent << { channel_id: channel_id, content: content, message_id: message_id }
        message_id
      end

      def reply(channel_id:, content:, reference_message_id: nil)
        @replies << { channel_id: channel_id, content: content, reference_message_id: reference_message_id }
        nil
      end

      def edit_message(channel_id:, message_id:, content:)
        @sent << { channel_id: channel_id, message_id: message_id, content: content, edit: true }
        nil
      end
    end
  end
end
