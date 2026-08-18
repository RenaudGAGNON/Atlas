# frozen_string_literal: true

module Atlas
  module Events
    class TurnCompleted < Base
      attribute :session_id, Types::String
      attribute :turn_number, Types::Integer
      attribute :summary, Types::String.optional.default(nil)
    end
  end
end
