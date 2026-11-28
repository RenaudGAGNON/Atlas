# frozen_string_literal: true

module Atlas
  module Router
    # Parsed answers from a Jev-like decide() call.
    class DecisionResult
      ChoiceAnswer = Data.define(:choice, :probabilities, :confidence)
      ScoreAnswer = Data.define(:score, :probabilities, :confidence)
      NoulAnswer = Data.define(:noul)

      attr_reader :answers, :model, :raw

      def initialize(answers:, model: nil, raw: nil)
        @answers = answers.transform_keys(&:to_s)
        @model = model
        @raw = raw
      end

      def [](key)
        @answers[key.to_s]
      end

      def choice(key)
        answer = self[key]
        answer.is_a?(ChoiceAnswer) ? answer.choice : nil
      end

      def score(key)
        answer = self[key]
        answer.is_a?(ScoreAnswer) ? answer.score : nil
      end

      def noul(key)
        answer = self[key]
        answer.is_a?(NoulAnswer) ? answer.noul : nil
      end

      def confidence(key)
        answer = self[key]
        return nil unless answer.respond_to?(:confidence)

        answer.confidence
      end

      def to_h
        {
          model: model,
          answers: answers.transform_values { |v| answer_to_h(v) }
        }
      end

      private

      def answer_to_h(answer)
        case answer
        when ChoiceAnswer
          { choice: answer.choice, probabilities: answer.probabilities, confidence: answer.confidence }
        when ScoreAnswer
          { score: answer.score, probabilities: answer.probabilities, confidence: answer.confidence }
        when NoulAnswer
          { noul: answer.noul }
        else
          answer
        end
      end
    end
  end
end
