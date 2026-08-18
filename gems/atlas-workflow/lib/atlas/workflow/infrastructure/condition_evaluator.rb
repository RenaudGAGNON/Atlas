# frozen_string_literal: true

module Atlas
  module Workflow
    class ConditionEvaluator
      TRUTHY = [true, "true", "yes", 1, "1"].freeze

      def self.truthy?(value)
        TRUTHY.include?(value)
      end

      def evaluate(expr, blackboard:, inputs: {})
        return true if expr.nil? || expr.to_s.strip.empty?

        path = expr.to_s
        value = resolve_path(path, blackboard: blackboard, inputs: inputs)
        self.class.truthy?(value)
      end

      def resolve_path(path, blackboard:, inputs: {})
        parts = path.split(".")
        root = parts.shift

        source = case root
                 when "inputs" then inputs
                 else blackboard.fetch(root, {})
                 end

        parts.reduce(source) do |current, key|
          break nil unless current.is_a?(Hash)

          current[key] || current[key.to_sym]
        end
      end
    end
  end
end
