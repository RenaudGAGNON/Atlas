# frozen_string_literal: true

module Atlas
  module Types
    class FrozenStringId < String
      def initialize(value)
        super(value.to_s.strip)
        raise ArgumentError, "identifier cannot be blank" if empty?

        freeze
      end
    end
  end
end
