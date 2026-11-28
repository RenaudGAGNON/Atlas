# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def desktop_screenshot
        Definition.build(:desktop_screenshot) do
          description "Capture a desktop screenshot (Computer Use)"
          capability "desktop:control"

          params do
            optional(:region).maybe(:string)
          end

          execute do |ctx:, region: nil|
            driver = ctx.respond_to?(:desktop_driver) && ctx.desktop_driver ? ctx.desktop_driver : Atlas::Tools::Desktop::NullDriver.new
            result = driver.screenshot(region: region)
            if result[:ok]
              Atlas::Response.text("screenshot ok", details: result)
            else
              Atlas::Response.denied(result[:reason] || "desktop unavailable")
            end
          end
        end
      end

      def desktop_click
        Definition.build(:desktop_click) do
          description "Click at desktop coordinates (Computer Use)"
          capability "desktop:control"

          params do
            required(:x).filled(:integer)
            required(:y).filled(:integer)
            optional(:button).maybe(:string)
          end

          execute do |ctx:, x:, y:, button: "left"|
            driver = ctx.respond_to?(:desktop_driver) && ctx.desktop_driver ? ctx.desktop_driver : Atlas::Tools::Desktop::NullDriver.new
            result = driver.click(x: x, y: y, button: button.to_sym)
            if result[:ok]
              Atlas::Response.text("click ok", details: result)
            else
              Atlas::Response.denied(result[:reason] || "desktop unavailable")
            end
          end
        end
      end

      def desktop_type
        Definition.build(:desktop_type) do
          description "Type text via desktop keyboard (Computer Use)"
          capability "desktop:control"

          params do
            required(:text).filled(:string)
          end

          execute do |ctx:, text:|
            driver = ctx.respond_to?(:desktop_driver) && ctx.desktop_driver ? ctx.desktop_driver : Atlas::Tools::Desktop::NullDriver.new
            result = driver.type(text: text)
            if result[:ok]
              Atlas::Response.text("type ok", details: result)
            else
              Atlas::Response.denied(result[:reason] || "desktop unavailable")
            end
          end
        end
      end
    end
  end
end
