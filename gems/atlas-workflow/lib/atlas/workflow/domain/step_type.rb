# frozen_string_literal: true

module Atlas
  module Workflow
    module StepType
      TOOL = :tool
      AGENT = :agent
      HUMAN = :human
      CONDITION = :condition
      PARALLEL = :parallel

      ALL = [TOOL, AGENT, HUMAN, CONDITION, PARALLEL].freeze

      def self.valid?(value)
        ALL.include?(value.to_sym)
      end

      def self.coerce(value)
        sym = value.to_sym
        raise Atlas::Types::ValidationError, "invalid step type: #{value}" unless valid?(sym)

        sym
      end
    end
  end
end
