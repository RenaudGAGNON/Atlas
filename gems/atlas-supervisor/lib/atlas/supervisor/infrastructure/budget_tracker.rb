# frozen_string_literal: true

module Atlas
  module Supervisor
    class BudgetTracker
      attr_reader :mission_budget, :budget, :limits

      def initialize(mission_budget: nil, limits: nil)
        @mission_budget = mission_budget
        @limits = limits || Atlas::Types::BudgetLimits.from_config(max_tokens: mission_budget.to_i)
        @budget = Atlas::Types::Budget.empty
        @started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def record_tokens(count)
        record(tokens: count.to_i)
      end

      def record(delta)
        @budget = @budget.merge_delta(delta)
        check_exceeded!
        @budget
      end

      def exhausted?
        check_wall_clock!
        @limits.exceeded?(@budget)
      end

      def remaining
        return nil unless @limits.max_tokens.positive?

        [@limits.max_tokens - @budget.tokens, 0].max
      end

      # Legacy alias used by RunTurn budget_guard integration.
      def consumed
        @budget.tokens
      end

      def budget_state
        @budget
      end

      private

      def check_exceeded!
        return unless @limits.exceeded?(@budget)

        raise Atlas::Types::BudgetExceededError, "budget exhausted: #{@budget.to_h}"
      end

      def check_wall_clock!
        elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started_at) * 1000).to_i
        @budget = @budget.merge_delta(wall_ms: elapsed_ms - @budget.wall_ms)
      end
    end
  end
end
