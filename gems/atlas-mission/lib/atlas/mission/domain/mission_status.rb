# frozen_string_literal: true

module Atlas
  module Mission
    module MissionStatus
      PENDING = :pending
      RUNNING = :running
      COMPLETED = :completed
      FAILED = :failed
      PAUSED = :paused

      ALL = [PENDING, RUNNING, COMPLETED, FAILED, PAUSED].freeze

      def self.coerce(value)
        sym = value.to_sym
        raise Atlas::Types::ValidationError, "invalid mission status: #{value}" unless ALL.include?(sym)

        sym
      end
    end
  end
end
