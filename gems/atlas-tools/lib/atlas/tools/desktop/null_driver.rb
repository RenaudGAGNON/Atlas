# frozen_string_literal: true

module Atlas
  module Tools
    module Desktop
      class NullDriver
        include Atlas::Ports::DesktopDriver

        def available?
          false
        end

        def backend
          "null"
        end

        def capabilities
          []
        end

        def screenshot(region: nil)
          { ok: false, reason: "desktop driver unavailable" }
        end

        def click(x:, y:, button: :left)
          { ok: false, reason: "desktop driver unavailable" }
        end

        def type(text:)
          { ok: false, reason: "desktop driver unavailable" }
        end

        def scroll(dx: 0, dy: 0)
          { ok: false, reason: "desktop driver unavailable" }
        end

        def drag(from:, to:)
          { ok: false, reason: "desktop driver unavailable" }
        end
      end
    end
  end
end
