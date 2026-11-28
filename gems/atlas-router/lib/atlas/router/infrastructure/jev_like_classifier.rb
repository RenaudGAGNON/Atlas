# frozen_string_literal: true

module Atlas
  module Router
    # ResolveModel classifier backed by a DecisionEngine (System One / chat).
    # Drops labels whose confidence is below +confidence_min+ so ResolveModel
    # falls through to default_model.
    class JevLikeClassifier
      DEFAULT_CONFIDENCE_MIN = 0.45

      def initialize(engine:, model: nil, confidence_min: DEFAULT_CONFIDENCE_MIN)
        @decide = Decide.new(engine: engine)
        @model = model
        @confidence_min = confidence_min.to_f
      end

      def call(task:, labels:)
        roles = Array(labels[:task_roles] || labels["task_roles"]).map(&:to_s).uniq
        types = Array(labels[:task_types] || labels["task_types"]).map(&:to_s).uniq
        return nil if roles.empty? && types.empty?

        questions = {}
        unless roles.empty?
          questions["task_role"] = DecisionQuestions::Choice.new(
            instructions: "Pick the best task_role for this software/agent task.",
            criteria: roles.to_h { |r| [r, "Role #{r}"] }
          )
        end
        unless types.empty?
          questions["task_type"] = DecisionQuestions::Choice.new(
            instructions: "Pick the best task_type for this software/agent task.",
            criteria: types.to_h { |t| [t, "Type #{t}"] }
          )
        end

        result = @decide.call(state: { "task" => task }, questions: questions, model: @model)
        return nil if result.failure?

        decision = result.value!
        picked = {}
        if (role = decision.choice("task_role")) && confident?(decision, "task_role")
          picked[:task_role] = role
        end
        if (type = decision.choice("task_type")) && confident?(decision, "task_type")
          picked[:task_type] = type
        end
        picked.empty? ? nil : picked
      rescue StandardError
        nil
      end

      private

      def confident?(decision, key)
        conf = decision.confidence(key)
        return true if conf.nil?

        conf.to_f >= @confidence_min
      end
    end
  end
end
