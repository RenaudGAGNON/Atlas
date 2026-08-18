# frozen_string_literal: true

module Atlas
  module Events
    class ToolExecuted < Base
      attribute :tool_name, Types::String
      attribute :success, Types::Bool
      attribute :duration_ms, Types::Integer.optional.default(nil)
    end
  end
end
