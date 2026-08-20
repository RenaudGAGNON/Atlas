# frozen_string_literal: true

module Atlas
  module Context
    class Slot
      attr_reader :name, :budget, :policy, :content, :tokens_used, :action

      def initialize(name:, budget:, policy:, summarizer: nil)
        @name = name.to_sym
        @budget = budget
        @policy = policy.is_a?(PackingPolicy) ? policy : PackingPolicy.new(policy, summarizer: summarizer)
        @content = +""
        @tokens_used = 0
        @action = :empty
      end

      def pack!(content, counter:)
        result = @policy.apply(content, @budget, counter: counter)
        @content = result[:content]
        @tokens_used = result[:tokens]
        @action = result[:action]
        self
      end

      def to_h
        {
          name: name,
          budget: budget,
          tokens_used: tokens_used,
          action: action,
          policy: policy.name
        }
      end
    end
  end
end
