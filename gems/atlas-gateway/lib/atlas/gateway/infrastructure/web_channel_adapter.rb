# frozen_string_literal: true

require "json"
require "securerandom"
require "thread"

module Atlas
  module Gateway
    # First-class web channel for the operator chat UI.
    class WebChannelAdapter
      include Atlas::Ports::ChannelAdapter

      Event = Data.define(:type, :channel_id, :user_id, :content, :message_id)

      def initialize
        @inbox = Queue.new
        @outbound = Hash.new { |h, k| h[k] = [] }
        @listeners = Hash.new { |h, k| h[k] = [] }
        @mutex = Mutex.new
        @running = false
      end

      def start
        @running = true
      end

      def stop
        @running = false
      end

      def read_event(timeout: nil)
        return nil unless @running

        if timeout
          begin
            @inbox.pop(true)
          rescue ThreadError
            sleep([timeout, 0.05].min)
            begin
              @inbox.pop(true)
            rescue ThreadError
              nil
            end
          end
        else
          @inbox.pop
        end
      end

      def send_message(channel_id:, content:, message_id: nil)
        id = message_id || SecureRandom.uuid
        push_outbound(channel_id, {
                        id: id,
                        role: "assistant",
                        content: content.to_s,
                        at: Time.now.utc.iso8601
                      })
        id
      end

      def reply(channel_id:, content:, reference_message_id: nil)
        send_message(channel_id: channel_id, content: content, message_id: reference_message_id)
      end

      def edit_message(channel_id:, message_id:, content:)
        push_outbound(channel_id, {
                        id: message_id || SecureRandom.uuid,
                        role: "assistant",
                        content: content.to_s,
                        edited: true,
                        at: Time.now.utc.iso8601
                      })
        message_id
      end

      # Operator SPA live updates (SSE / WebSocket).
      def publish_chat_event(channel_id, event)
        push_outbound(channel_id, event.transform_keys(&:to_sym))
      end

      # Inject a user message from the operator UI.
      def enqueue_user_message(user_id:, channel_id:, content:, thread_id: nil)
        message_id = SecureRandom.uuid
        push_outbound(channel_id, {
                        id: message_id,
                        role: "user",
                        content: content.to_s,
                        thread_id: thread_id,
                        at: Time.now.utc.iso8601
                      })
        @inbox << Event.new(
          type: :message,
          channel_id: channel_id,
          user_id: user_id,
          content: content.to_s,
          message_id: message_id
        )
        message_id
      end

      def messages_for(channel_id)
        @mutex.synchronize { @outbound[channel_id].dup }
      end

      def on_message(channel_id, &block)
        @mutex.synchronize { @listeners[channel_id] << block }
      end

      private

      def push_outbound(channel_id, message)
        listeners = nil
        @mutex.synchronize do
          @outbound[channel_id] << message
          listeners = @listeners[channel_id].dup
        end
        listeners.each { |l| l.call(message) }
      end
    end
  end
end
