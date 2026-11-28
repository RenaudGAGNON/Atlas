# frozen_string_literal: true

require "json"
require "net/http"
require "timeout"
require "uri"

module Atlas
  module Router
    # Native llama.cpp Decision Model client (Laya / OpenJev / …) via POST /v1/systemone.
    # See https://huggingface.co/blog/ggml-org/decision-models-in-llamacpp
    class SystemOneEngine
      include Atlas::Ports::DecisionEngine

      DEFAULT_TIMEOUT = 12

      def initialize(base_url:, model:, api_key: "local", timeout: DEFAULT_TIMEOUT, http: Net::HTTP)
        @base_url = base_url.to_s.chomp("/")
        @model = model.to_s
        @api_key = api_key.to_s
        @timeout = timeout.to_f
        @http = http
      end

      def decide(state:, questions:, model: nil)
        q = DecisionQuestions.coerce(questions)
        payload_model = (model || @model).to_s
        raise Error, "decision model required" if payload_model.empty?

        payload = {
          model: payload_model,
          state: normalize_state(state),
          questions: q.transform_values(&:to_prompt_h)
        }

        body = Timeout.timeout(@timeout) { post_systemone(payload) }
        parse_structured(body, q, model: payload_model)
      end

      private

      def normalize_state(state)
        case state
        when String then state
        when Hash then state.transform_keys(&:to_s)
        when Array then state
        else state.to_s
        end
      end

      def post_systemone(payload)
        uri = URI.parse("#{@base_url}/systemone")
        response = @http.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: @timeout) do |http|
          request = Net::HTTP::Post.new(uri)
          request["Authorization"] = "Bearer #{@api_key}" unless @api_key.empty?
          request["Content-Type"] = "application/json"
          request.body = JSON.generate(payload)
          http.request(request)
        end

        unless response.is_a?(Net::HTTPSuccess)
          raise Error, "systemone failed (HTTP #{response.code}): #{response.body.to_s[0, 240]}"
        end

        JSON.parse(response.body)
      end

      def parse_structured(body, questions, model:)
        answers_raw = body["answers"] || body[:answers] || {}
        answers = {}
        questions.each do |id, question|
          payload = answers_raw[id] || answers_raw[id.to_sym] || {}
          payload = payload.transform_keys(&:to_s) if payload.is_a?(Hash)
          answers[id] = parse_answer(question, payload)
        end
        DecisionResult.new(answers: answers, model: model, raw: body)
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
