# frozen_string_literal: true

module Atlas
  module Types
    module Enums
      SCOPES = %i[user session mission global].freeze
      COGNITIVE_TYPES = %i[fact decision failure skill].freeze
      TASK_STATUSES = %i[pending running completed failed cancelled].freeze

      Scope = Types::Symbol.enum(*SCOPES)
      CognitiveType = Types::Symbol.enum(*COGNITIVE_TYPES)
      TaskStatus = Types::Symbol.enum(*TASK_STATUSES)
    end
  end
end
