# frozen_string_literal: true

require_relative "plugin/registry"

module Atlas
  module Plugin
    class << self
      def register(name, &block)
        Registry.instance.register(name, &block)
      end

      def registry
        Registry.instance
      end

      def reset!
        Registry.reset!
      end
    end
  end
end
