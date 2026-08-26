# frozen_string_literal: true

require "json"

module Atlas
  module Supervisor
    class HandoffSummarizer
      MAX_CHARS = 2_000

      def call(task:, messages: [], blackboard_slice: {})
        parts = ["Task: #{task}"]
        parts << "Blackboard: #{compact_json(blackboard_slice)}" unless blackboard_slice.empty?
        transcript = Array(messages).last(6).map do |message|
          role = message[:role] || message["role"]
          content = (message[:content] || message["content"]).to_s[0, 400]
          "#{role}: #{content}"
        end
        parts << transcript.join("\n") unless transcript.empty?
        parts.join("\n\n")[0, MAX_CHARS]
      end

      private

      def compact_json(value)
        JSON.generate(value)
      rescue StandardError
        value.to_s
      end
    end
  end
end
