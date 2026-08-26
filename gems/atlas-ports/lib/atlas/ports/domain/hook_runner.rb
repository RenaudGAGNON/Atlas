# frozen_string_literal: true

module Atlas
  module Ports
    module HookRunner
      def emit(event:, payload: {})
        raise NotImplementedError, "#{self.class}#emit"
      end
    end
  end
end
