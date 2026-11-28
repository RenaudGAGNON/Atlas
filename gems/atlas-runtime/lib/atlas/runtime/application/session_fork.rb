# frozen_string_literal: true

require "securerandom"

module Atlas
  module Runtime
    class SessionFork
      include Atlas::Types::ResultMixin

      def initialize(event_store:)
        @event_store = event_store
        @query = SessionLogQuery.new(event_store: event_store)
        @recorder = SessionLogRecorder.new(event_store: event_store)
      end

      def call(from_session_id:, from_event_id:, new_session_id: nil)
        result = @query.call(session_id: from_session_id)
        return result if result.failure?

        records = result.value![:records]
        idx = records.index { |r| r[:id].to_s == from_event_id.to_s || r[:seq].to_s == from_event_id.to_s }
        return failure(Atlas::Types::ValidationError.new("event not found: #{from_event_id}")) unless idx

        new_id = (new_session_id || SecureRandom.uuid).to_s
        sliced = records[0..idx]
        sliced.each do |rec|
          payload = rec[:payload].is_a?(Hash) ? rec[:payload].dup : {}
          payload = payload.merge(
            "parent_session_id" => from_session_id.to_s,
            "forked_from_event_id" => from_event_id.to_s
          )
          @recorder.append(
            session_id: new_id,
            turn_id: rec[:turn_id].to_s,
            source: rec[:source],
            payload: payload
          )
        end
        @event_store.flush! if @event_store.respond_to?(:flush!)

        success(
          parent_session_id: from_session_id.to_s,
          session_id: new_id,
          from_event_id: from_event_id.to_s,
          copied: sliced.size
        )
      rescue StandardError => e
        failure(e)
      end
    end
  end
end
