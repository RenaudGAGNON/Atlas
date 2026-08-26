# frozen_string_literal: true

module Atlas
  module Ports
    # Plugin contribution surface for the operator UI / API.
    module AdminExtension
      def menu_items
        raise NotImplementedError, "#{self.class}#menu_items"
      end

      def rack_app
        raise NotImplementedError, "#{self.class}#rack_app"
      end

      def ui_contrib
        raise NotImplementedError, "#{self.class}#ui_contrib"
      end
    end
  end
end
