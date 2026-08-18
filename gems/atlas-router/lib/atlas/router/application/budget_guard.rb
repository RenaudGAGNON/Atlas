# frozen_string_literal: true

module Atlas
  module Router
    class BudgetGuard
      include Atlas::Types::ResultMixin

      DEFAULT_TOKEN_ESTIMATE = 500

      def initialize(config: {})
        @max_cost_usd = config["max_cost_usd"] || config[:max_cost_usd]
        @max_tokens = config["max_tokens"] || config[:max_tokens]
      end

      def call(budget_state:, estimate: DEFAULT_TOKEN_ESTIMATE)
        tokens = budget_state[:tokens] || budget_state["tokens"] || budget_state.consumed
        cost = budget_state[:cost_usd] || budget_state["cost_usd"] || 0.0

        if @max_tokens && tokens.to_i + estimate.to_i > @max_tokens.to_i
          return failure(budget_exceeded_response("token budget exceeded"))
        end

        if @max_cost_usd && cost.to_f > @max_cost_usd.to_f
          return failure(budget_exceeded_response("cost budget exceeded"))
        end

        success(allowed: true)
      end

      private

      def budget_exceeded_response(message)
        Atlas::Response.build do |r|
          r.text message
          r.code Atlas::Response::Codes::BUDGET_EXCEEDED
        end
      end
    end
  end
end
