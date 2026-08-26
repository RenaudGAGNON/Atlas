# frozen_string_literal: true

module Atlas
  module Ports
    module ChannelAuth
      def authorized?(user_id:, channel_id: nil, surface: nil)
        raise NotImplementedError, "#{self.class}#authorized?"
      end
    end
  end
end
