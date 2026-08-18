# frozen_string_literal: true

module Atlas
  module Types
    class BudgetExceededError < Atlas::Error
      def initialize(message = "budget exceeded")
        super
      end
    end
  end
end
