# frozen_string_literal: true

require_relative "desktop/null_driver"
require_relative "desktop/x11_driver"

module Atlas
  module Tools
    module Desktop
      module_function

      # Resolve Computer Use backend.
      # ATLAS_DESKTOP_DRIVER=null|x11|auto (default auto).
      def resolve(env: ENV)
        case env.fetch("ATLAS_DESKTOP_DRIVER", "auto").to_s.downcase
        when "null", "none", "off"
          NullDriver.new
        when "x11"
          X11Driver.new(env: env)
        else
          x11 = X11Driver.new(env: env)
          x11.available? ? x11 : NullDriver.new
        end
      end
    end
  end
end
