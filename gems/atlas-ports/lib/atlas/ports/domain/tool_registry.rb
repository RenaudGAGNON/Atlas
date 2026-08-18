# frozen_string_literal: true

module Atlas
  module Ports
    module ToolRegistry
      def register(name, tool_class)
        raise NotImplementedError, "#{self.class}#register"
      end

      def fetch(name)
        raise NotImplementedError, "#{self.class}#fetch"
      end

      def list
        raise NotImplementedError, "#{self.class}#list"
      end
    end
  end
end
