# frozen_string_literal: true

module Atlas
  module Runtime
    module Events
      class StateTransitioned < Base
        attribute :session_id, Types::String
        attribute :turn_id, Types::String
        attribute :from_state, Types::Symbol
        attribute :to_state, Types::Symbol
        attribute :trigger, Types::Symbol
      end
    end
  end
end
