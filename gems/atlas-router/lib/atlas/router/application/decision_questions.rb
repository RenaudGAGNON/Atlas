# frozen_string_literal: true

module Atlas
  module Router
    # Jev-like question types (Choice / Score / Noul).
    module DecisionQuestions
      module_function

      def stringify_keys(hash)
        Hash(hash).each_with_object({}) { |(k, v), acc| acc[k.to_s] = v.to_s }
      end

      Choice = Data.define(:instructions, :criteria) do
        def type = :choice

        def to_prompt_h
          {
            type: "choice",
            instructions: instructions.to_s,
            criteria: DecisionQuestions.stringify_keys(criteria)
          }
        end
      end

      Score = Data.define(:instructions, :criteria) do
        def type = :score

        def to_prompt_h
          {
            type: "score",
            instructions: instructions.to_s,
            criteria: DecisionQuestions.stringify_keys(criteria)
          }
        end
      end

      Noul = Data.define(:instructions) do
        def type = :noul

        def to_prompt_h
          { type: "noul", instructions: instructions.to_s }
        end
      end

      def coerce(questions)
        Hash(questions).each_with_object({}) do |(key, value), acc|
          acc[key.to_s] = coerce_one(value)
        end
      end

      def coerce_one(value)
        return value if value.is_a?(Choice) || value.is_a?(Score) || value.is_a?(Noul)

        h = value.is_a?(Hash) ? value.transform_keys(&:to_s) : {}
        case h["type"].to_s
        when "choice"
          Choice.new(instructions: h["instructions"], criteria: h["criteria"] || {})
        when "score"
          Score.new(instructions: h["instructions"], criteria: h["criteria"] || {})
        when "noul"
          Noul.new(instructions: h["instructions"])
        else
          raise Error, "unknown decision question type: #{h['type'].inspect}"
        end
      end
    end
  end
end
