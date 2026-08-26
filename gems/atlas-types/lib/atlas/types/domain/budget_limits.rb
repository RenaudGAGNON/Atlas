# frozen_string_literal: true

module Atlas
  module Types
    class BudgetLimits < Data.define(:max_tokens, :max_usd_cents, :max_wall_ms, :max_tool_calls, :max_iterations)
      def self.from_config(hash)
        h = (hash || {}).transform_keys(&:to_sym)
        usd_cents = h[:max_usd_cents].to_i
        if usd_cents.zero? && h[:max_cost_usd]
          usd_cents = (h[:max_cost_usd].to_f * 100).to_i
        end
        new(
          max_tokens: h[:max_tokens].to_i,
          max_usd_cents: usd_cents,
          max_wall_ms: h[:max_wall_ms].to_i,
          max_tool_calls: h[:max_tool_calls].to_i,
          max_iterations: h[:max_iterations].to_i
        )
      end

      def exceeded?(consumed)
        return true if max_tokens.positive? && consumed.tokens >= max_tokens
        return true if max_usd_cents.positive? && consumed.usd_cents >= max_usd_cents
        return true if max_wall_ms.positive? && consumed.wall_ms >= max_wall_ms
        return true if max_tool_calls.positive? && consumed.tool_calls >= max_tool_calls
        return true if max_iterations.positive? && consumed.iterations >= max_iterations

        false
      end
    end
  end
end
