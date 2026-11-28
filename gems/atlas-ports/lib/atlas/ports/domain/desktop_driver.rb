# frozen_string_literal: true

module Atlas
  module Ports
    # Optional desktop control (EPIC-62). Default NullDriver is unavailable.
    module DesktopDriver
      def available?
        raise NotImplementedError, "#{self.class}#available?"
      end

      def screenshot(region: nil)
        raise NotImplementedError, "#{self.class}#screenshot"
      end

      def click(x:, y:, button: :left)
        raise NotImplementedError, "#{self.class}#click"
      end

      def type(text:)
        raise NotImplementedError, "#{self.class}#type"
      end

      def scroll(dx: 0, dy: 0)
        raise NotImplementedError, "#{self.class}#scroll"
      end

      def drag(from:, to:)
        raise NotImplementedError, "#{self.class}#drag"
      end
    end
  end
end
