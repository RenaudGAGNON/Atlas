# frozen_string_literal: true

module Atlas
  module Runtime
    module Events
      class SpanRecorded < Base
        attribute :session_id, Types::String
        attribute :turn_id, Types::String
        attribute :kind, Types::String
        attribute :duration_ms, Types::Integer.optional.default(nil)
        attribute :trace_id, Types::String.optional.default(nil)
        attribute :span_id, Types::String.optional.default(nil)
        attribute :parent_span_id, Types::String.optional.default(nil)
        attribute :team, Types::String.optional.default(nil)
        attribute :role, Types::String.optional.default(nil)
        attribute :model, Types::String.optional.default(nil)
        attribute :tool_call_count, Types::Integer.optional.default(nil)
        attribute :tokens_est, Types::Integer.optional.default(nil)
        attribute :tool_name, Types::String.optional.default(nil)
        attribute :tool_names, Types::Array.of(Types::String).optional.default(nil)
        attribute :tool_successes, Types::Integer.optional.default(nil)
        attribute :tool_failures, Types::Integer.optional.default(nil)
      end
    end
  end
end
