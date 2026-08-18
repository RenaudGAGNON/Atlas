# frozen_string_literal: true

module Atlas
  module Mcp
    class Error < Atlas::Error
      attr_reader :code

      def initialize(message = nil, code: nil)
        @code = code
        super(message)
      end
    end
  end
end
