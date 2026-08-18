# frozen_string_literal: true

module Atlas
  module Supervisor
    class BudgetTracker
      attr_reader :mission_budget, :consumed

      def initialize(mission_budget: nil)
        @mission_budget = mission_budget
        @consumed = 0
      end

      def record_tokens(count)
        @consumed += count.to_i
      end

      def exhausted?
        return false unless @mission_budget

        @consumed >= @mission_budget.to_i
      end

      def remaining
        return nil unless @mission_budget

        [@mission_budget.to_i - @consumed, 0].max
      end
    end
  end
end
