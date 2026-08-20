# frozen_string_literal: true

module Atlas
  module Context
    class HeuristicSummarizer
      ELLIPSIS = "\n...[summarized]...\n"

      def call(text, budget, counter)
        max_chars = budget * counter.chars_per_token
        source = text.to_s
        return source if source.length <= max_chars

        head = (max_chars * 0.7).to_i
        tail = max_chars - head - ELLIPSIS.length
        return source[0, max_chars] if tail <= 0

        "#{source[0, head]}#{ELLIPSIS}#{source[-tail, tail]}"
      end
    end
  end
end
