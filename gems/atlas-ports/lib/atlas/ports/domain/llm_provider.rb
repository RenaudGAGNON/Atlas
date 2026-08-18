# frozen_string_literal: true

module Atlas
  module Ports
    module LlmProvider
      def complete(messages:, model:, tools: [], stream: false, &block)
        raise NotImplementedError, "#{self.class}#complete"
      end

      def cancel(**)
        nil
      end
    end
  end
end
