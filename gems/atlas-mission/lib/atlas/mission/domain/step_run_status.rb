# frozen_string_literal: true

module Atlas
  module Mission
    module StepRunStatus
      PENDING = :pending
      RUNNING = :running
      DONE = :done
      FAILED = :failed
      SKIPPED = :skipped
      WAITING_HUMAN = :waiting_human

      ALL = [PENDING, RUNNING, DONE, FAILED, SKIPPED, WAITING_HUMAN].freeze
      TERMINAL = [DONE, FAILED, SKIPPED].freeze

      def self.terminal?(status)
        TERMINAL.include?(status)
      end

      def self.coerce(value)
        sym = value.to_sym
        raise Atlas::Types::ValidationError, "invalid step run status: #{value}" unless ALL.include?(sym)

        sym
      end
    end
  end
end
