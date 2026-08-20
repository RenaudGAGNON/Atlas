# frozen_string_literal: true

module Atlas
  module Context
    class PackingPolicy
      POLICIES = %i[keep summarize drop].freeze

      attr_reader :name

      def initialize(name, summarizer: nil)
        @name = name.to_sym
        raise Atlas::Types::ValidationError, "invalid packing policy: #{name}" unless POLICIES.include?(@name)

        @summarizer = summarizer
        @heuristic = HeuristicSummarizer.new
      end

      def apply(content, budget, counter:)
        text = content.to_s
        tokens = counter.count(text)
        return { content: text, tokens: tokens, action: :keep } if tokens <= budget

        case @name
        when :keep
          raise Atlas::Types::ValidationError,
                "slot overflow with keep policy (#{tokens} > #{budget})"
        when :summarize
          summarized = summarize(text, budget, counter)
          { content: summarized, tokens: counter.count(summarized), action: :summarize }
        when :drop
          dropped = drop_to_budget(text, budget, counter)
          { content: dropped, tokens: counter.count(dropped), action: :drop }
        end
      end

      private

      def summarize(text, budget, counter)
        if @summarizer
          @summarizer.call(text, budget, counter)
        else
          @heuristic.call(text, budget, counter)
        end
      rescue StandardError
        @heuristic.call(text, budget, counter)
      end

      def drop_to_budget(text, budget, counter)
        max_chars = budget * counter.chars_per_token
        return text if text.length <= max_chars

        text[-max_chars, max_chars] || text
      end
    end
  end
end
