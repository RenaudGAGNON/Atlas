# frozen_string_literal: true

module Atlas
  module Events
    class TaskFailed < Base
      attribute :mission_id, Types::String
      attribute :task_id, Types::String
      attribute :error_message, Types::String
      attribute :retryable, Types::Bool.default(false)
    end
  end
end
