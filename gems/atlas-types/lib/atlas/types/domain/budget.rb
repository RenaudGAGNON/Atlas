# frozen_string_literal: true

module Atlas
  module Types
    Budget = Data.define(:tokens, :usd_cents, :wall_ms, :tool_calls, :iterations) do
      def self.empty
        new(tokens: 0, usd_cents: 0, wall_ms: 0, tool_calls: 0, iterations: 0)
      end

      def self.from_hash(hash)
        h = hash.transform_keys(&:to_sym)
        new(
          tokens: h[:tokens].to_i,
          usd_cents: h[:usd_cents].to_i,
          wall_ms: h[:wall_ms].to_i,
          tool_calls: h[:tool_calls].to_i,
          iterations: h[:iterations].to_i
        )
      end

      def merge_delta(delta)
        Budget.new(
          tokens: tokens + delta[:tokens].to_i,
          usd_cents: usd_cents + delta[:usd_cents].to_i,
          wall_ms: wall_ms + delta[:wall_ms].to_i,
          tool_calls: tool_calls + delta[:tool_calls].to_i,
          iterations: iterations + delta[:iterations].to_i
        )
      end

      def to_h
        { tokens: tokens, usd_cents: usd_cents, wall_ms: wall_ms, tool_calls: tool_calls, iterations: iterations }
      end
    end
  end
end
