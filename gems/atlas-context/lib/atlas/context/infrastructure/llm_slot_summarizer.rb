# frozen_string_literal: true

require "timeout"

module Atlas
  module Context
    class LlmSlotSummarizer
      TIMEOUT = 5

      def self.enabled?
        !ENV["OPENAI_API_KEY"].to_s.strip.empty? || ENV["ATLAS_LLM_SUMMARIZE"] == "1"
      end

      def initialize(complete:, model:, timeout: TIMEOUT, fallback: HeuristicSummarizer.new)
        @complete = complete
        @model = model
        @timeout = timeout
        @fallback = fallback
      end

      def call(text, budget, counter)
        summary = complete_summary(text, budget, counter)
        fit(summary, budget, counter)
      rescue StandardError
        @fallback.call(text, budget, counter)
      end

      private

      def complete_summary(text, budget, counter)
        clipped = clip_input(text, budget, counter)
        result = Timeout.timeout(@timeout) do
          @complete.call(
            messages: [
              {
                role: :system,
                content: "Summarize to fit #{budget} tokens. Keep key facts. Reply with the summary only."
              },
              { role: :user, content: clipped }
            ],
            model: @model
          )
        end
        extract_content(result)
      end

      def clip_input(text, budget, counter)
        max_chars = [text.to_s.length, budget * counter.chars_per_token * 8].min
        text.to_s[0, max_chars]
      end

      def extract_content(result)
        return result if result.is_a?(String)
        return result[:content].to_s if result.is_a?(Hash) && result.key?(:content)
        return result["content"].to_s if result.is_a?(Hash) && result.key?("content")
        return result.content.to_s if result.respond_to?(:content)

        result.to_s
      end

      def fit(summary, budget, counter)
        return summary if counter.count(summary) <= budget

        @fallback.call(summary, budget, counter)
      end
    end
  end
end
