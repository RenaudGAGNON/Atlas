# frozen_string_literal: true

module Atlas
  module Context
    class AdaptivePacker
      WEIGHTS = {
        recency: 0.35,
        tool_error: 0.25,
        citation: 0.20,
        length_penalty: 0.20
      }.freeze

      def score_message(message, index:, total:)
        content = message[:content] || message["content"]
        content = content.to_s
        recency = total.positive? ? index.to_f / total : 0.0
        tool_error = content.match?(/error|failed|denied/i) ? 1.0 : 0.0
        citation = content.match?(%r{\b[\./][\w./-]+\b}) ? 1.0 : 0.0
        length_penalty = [content.length / 4000.0, 1.0].min

        (WEIGHTS[:recency] * recency) +
          (WEIGHTS[:tool_error] * tool_error) +
          (WEIGHTS[:citation] * citation) -
          (WEIGHTS[:length_penalty] * length_penalty)
      end

      def pack_messages(messages, budget_chars:)
        return messages if messages.empty?

        scored = messages.each_with_index.map do |msg, idx|
          [msg, score_message(msg, index: idx, total: messages.length)]
        end
        scored.sort_by! { |(_, score)| -score }

        packed = []
        used = 0
        scored.each do |msg, _score|
          size = (msg[:content] || msg["content"]).to_s.length
          next if used + size > budget_chars

          packed << msg
          used += size
        end
        packed.sort_by { |msg| messages.index(msg) || 0 }
      end
    end
  end
end
