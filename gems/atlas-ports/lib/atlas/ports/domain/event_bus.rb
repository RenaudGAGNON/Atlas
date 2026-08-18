# frozen_string_literal: true

module Atlas
  module Ports
    module EventBus
      def publish(event)
        raise NotImplementedError, "#{self.class}#publish"
      end

      def subscribe(event_class, &)
        raise NotImplementedError, "#{self.class}#subscribe"
      end
    end
  end
end
