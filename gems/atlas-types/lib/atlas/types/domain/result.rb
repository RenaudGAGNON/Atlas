# frozen_string_literal: true

module Atlas
  module Types
    # Dry::Monads Result helpers for Atlas use cases.
    module ResultMixin
      include Dry::Monads[:result]

      module_function

      def success(value = nil)
        Dry::Monads::Success(value)
      end

      def failure(error)
        Dry::Monads::Failure(error)
      end
    end

    Result = ResultMixin
  end
end
