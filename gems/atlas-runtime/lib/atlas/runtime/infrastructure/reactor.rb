# frozen_string_literal: true

module Atlas
  module Runtime
    class Reactor
      def self.run(&)
        if async_available?
          Async(&).wait
        else
          yield
        end
      end

      def self.schedule(&)
        if async_available?
          Async(&)
        else
          yield
        end
      end

      def self.async_available?
        defined?(Async)
      end
    end
  end
end
