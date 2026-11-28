# frozen_string_literal: true

module Atlas
  module Router
    # Application entry: typed decide(state, questions) via a DecisionEngine.
    class Decide
      include Atlas::Types::ResultMixin

      def initialize(engine:)
        @engine = engine
      end

      def call(state:, questions:, model: nil)
        coerced = DecisionQuestions.coerce(questions)
        raise Error, "questions required" if coerced.empty?

        result = @engine.decide(state: state, questions: coerced, model: model)
        success(result)
      rescue StandardError => e
        failure(e)
      end
    end
  end
end
