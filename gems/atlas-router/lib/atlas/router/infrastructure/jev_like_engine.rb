# frozen_string_literal: true

require "json"
require "timeout"

module Atlas
  module Router
    # Local Jev-like decision layer over any OpenAI-compatible `complete` callable
    # (llama-server, Ollama, OpenRouter, …).
    class JevLikeEngine
      include Atlas::Ports::DecisionEngine

      DEFAULT_TIMEOUT = 12
      SYSTEM_PROMPT = <<~PROMPT.freeze
        You are a typed decision engine (Jev-like).
        Given state and questions, answer ONLY with JSON:
        {"answers":{"<id>":{...}}}
        Answer shapes:
        - choice: {"choice":"<key>","confidence":0.0-1.0,"probabilities":{"<key>":0.0-1.0,...}}
        - score: {"score":0.0-1.0,"confidence":0.0-1.0,"probabilities":{}}
        - noul: {"noul":0.0-1.0}
        choice must be one of the criteria keys. probabilities should sum ~1 for choice.
        No markdown, no prose.
      PROMPT

      def initialize(complete:, model:, timeout: DEFAULT_TIMEOUT, temperature: 0)
        @complete = complete
        @model = model
        @timeout = timeout.to_f
        @temperature = temperature
      end

      def decide(state:, questions:, model: nil)
        q = DecisionQuestions.coerce(questions)
        payload_model = (model || @model).to_s
        raise Error, "decision model required" if payload_model.empty?

        raw = Timeout.timeout(@timeout) do
          @complete.call(
            messages: messages(state, q),
            model: payload_model
          )
        end
        content = extract_content(raw)
        parse(content, q, model: payload_model, raw: content)
      end

      private

      def messages(state, questions)
        [
          { role: :system, content: SYSTEM_PROMPT },
          {
            role: :user,
            content: JSON.generate(
              state: normalize_state(state),
              questions: questions.transform_values(&:to_prompt_h)
            )
          }
        ]
      end

      def normalize_state(state)
        case state
        when String then state
        when Hash then state.transform_keys(&:to_s)
        when Array then state
        else state.to_s
        end
      end

      def extract_content(result)
        return result if result.is_a?(String)
        return result[:content].to_s if result.is_a?(Hash) && result.key?(:content)
        return result["content"].to_s if result.is_a?(Hash) && result.key?("content")
        return result.content.to_s if result.respond_to?(:content)

        result.to_s
      end

      def parse(content, questions, model:, raw:)
        json = JSON.parse(extract_json(content))
        answers_raw = json["answers"] || json[:answers] || json
        answers = {}
        questions.each do |id, question|
          payload = answers_raw[id] || answers_raw[id.to_sym] || {}
          payload = payload.transform_keys(&:to_s) if payload.is_a?(Hash)
          answers[id] = parse_answer(question, payload)
        end
        DecisionResult.new(answers: answers, model: model, raw: raw)
      end

      def extract_json(content)
        text = content.to_s
        match = text[/\{.*\}/m]
        raise Error, "decision engine returned no JSON" if match.nil? || match.empty?

        match
      end

      def parse_answer(question, payload)
        case question.type
        when :choice
          choice = payload["choice"].to_s
          allowed = question.criteria.keys.map(&:to_s)
          unless allowed.empty? || allowed.include?(choice)
            raise Error, "invalid choice #{choice.inspect} for keys #{allowed.inspect}"
          end

          DecisionResult::ChoiceAnswer.new(
            choice: choice,
            probabilities: float_hash(payload["probabilities"]),
            confidence: clamp01(payload["confidence"] || payload.dig("probabilities", choice) || 0.0)
          )
        when :score
          DecisionResult::ScoreAnswer.new(
            score: clamp01(payload["score"]),
            probabilities: float_hash(payload["probabilities"]),
            confidence: clamp01(payload["confidence"] || 0.0)
          )
        when :noul
          DecisionResult::NoulAnswer.new(noul: clamp01(payload["noul"]))
        else
          raise Error, "unsupported question type #{question.type}"
        end
      end

      def float_hash(value)
        Hash(value).each_with_object({}) { |(k, v), acc| acc[k.to_s] = clamp01(v) }
      end

      def clamp01(value)
        f = value.to_f
        return 0.0 if f.nan?

        [[f, 0.0].max, 1.0].min
      end
    end
  end
end
