# frozen_string_literal: true

module Atlas
  module Context
    module BudgetSessionStore
      module_function

      def record(plan)
        Thread.current[:atlas_last_budget_plan] = plan
      end

      def last
        Thread.current[:atlas_last_budget_plan]
      end

      def clear!
        Thread.current[:atlas_last_budget_plan] = nil
      end
    end
  end
end
