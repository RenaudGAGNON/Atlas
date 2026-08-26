# frozen_string_literal: true

module Atlas
  module Ports
    module ChannelAdapter
      def start
        raise NotImplementedError, "#{self.class}#start"
      end

      def stop
        raise NotImplementedError, "#{self.class}#stop"
      end

      def read_event(timeout: nil)
        raise NotImplementedError, "#{self.class}#read_event"
      end

      def send_message(channel_id:, content:, message_id: nil)
        raise NotImplementedError, "#{self.class}#send_message"
      end

      def reply(channel_id:, content:, reference_message_id: nil)
        raise NotImplementedError, "#{self.class}#reply"
      end

      def edit_message(channel_id:, message_id:, content:)
        raise NotImplementedError, "#{self.class}#edit_message"
      end
    end
  end
end
