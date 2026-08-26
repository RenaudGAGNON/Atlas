# frozen_string_literal: true

module Atlas
  module Runtime
    module Events
      # Append-only session trajectory record (EPIC-45).
      # Stored in runtime_events with kind SessionLogRecorded.
      class SessionLogRecorded < Base
        attribute :session_id, Types::String
        attribute :turn_id, Types::String
        attribute :seq, Types::Integer
        attribute :source, Types::String
        attribute :payload, Types::Hash
        attribute :parent_span_id, Types::String.optional.default(nil)
      end
    end
  end
end
