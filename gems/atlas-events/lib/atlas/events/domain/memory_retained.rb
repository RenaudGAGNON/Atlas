# frozen_string_literal: true

module Atlas
  module Events
    class MemoryRetained < Base
      attribute :scope, Types::Symbol
      attribute :cognitive_type, Types::Symbol
      attribute :content_preview, Types::String

      def self.symbol_attributes
        %i[scope cognitive_type]
      end
    end
  end
end
