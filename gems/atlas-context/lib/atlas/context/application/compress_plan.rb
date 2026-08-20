# frozen_string_literal: true

module Atlas
  module Context
    class CompressPlan
      include Atlas::Types::ResultMixin

      VOLATILE_SLOTS = %i[tool_results relevant_files project_memory decisions].freeze
      DEFAULT_RATIO = 0.5

      def initialize(token_counter: HeuristicTokenCounter.new, summarizer: nil)
        @token_counter = token_counter
        @summarizer = summarizer
      end

      def call(plan, ratio: DEFAULT_RATIO)
        return failure(Atlas::Types::NotFoundError.new("no budget plan to compress")) unless plan

        factor = ratio.to_f
        factor = DEFAULT_RATIO if factor <= 0 || factor > 1

        new_slots = plan.slots.map { |slot| compress_slot(slot, factor) }
        success(
          BudgetPlan.new(
            window: plan.window,
            slots: new_slots,
            reserve_tokens: plan.reserve_tokens,
            conversation_messages: plan.conversation_messages
          )
        )
      rescue Atlas::Types::ValidationError => e
        failure(e)
      end

      private

      def compress_slot(slot, factor)
        return slot unless VOLATILE_SLOTS.include?(slot.name)

        tighter_budget = [(slot.budget * factor).floor, 1].max
        compressed = Slot.new(name: slot.name, budget: tighter_budget, policy: :summarize, summarizer: @summarizer)
        compressed.pack!(slot.content, counter: @token_counter)
        compressed
      end
    end
  end
end
