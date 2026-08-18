# frozen_string_literal: true

module Atlas
  module Response
    module Codes
      SUCCESS = :SUCCESS
      PARTIAL = :PARTIAL
      VALIDATION_FAILED = :VALIDATION_FAILED
      TOOL_DENIED = :TOOL_DENIED
      BUDGET_EXCEEDED = :BUDGET_EXCEEDED
      INTERRUPTED = :INTERRUPTED

      ALL = [
        SUCCESS,
        PARTIAL,
        VALIDATION_FAILED,
        TOOL_DENIED,
        BUDGET_EXCEEDED,
        INTERRUPTED
      ].freeze
    end
  end
end
