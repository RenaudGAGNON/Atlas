# frozen_string_literal: true

module Atlas
  module Context
    class BudgetPlan
      RESERVE_RATIO = 0.15
      MAX_ALLOC_RATIO = 0.85

      attr_reader :window, :slots, :reserve_tokens, :total_tokens, :conversation_messages

      def initialize(window:, slots:, reserve_tokens:, conversation_messages: [])
        @window = window
        @slots = slots
        @reserve_tokens = reserve_tokens
        @conversation_messages = conversation_messages
        @total_tokens = slots.sum(&:tokens_used)
        validate!
      end

      def to_messages
        messages = []
        system_content = slot_content(:system)
        messages << { role: :system, content: system_content } unless system_content.empty?

        mission_content = [
          slot_content(:mission),
          slot_content(:project_memory),
          slot_content(:decisions),
          slot_content(:relevant_files)
        ].reject(&:empty?).join("\n\n")

        messages << { role: :system, content: mission_content } unless mission_content.empty?

        tool_block = slot_content(:tool_results)
        messages << { role: :system, content: tool_block } unless tool_block.empty?

        messages.concat(@conversation_messages)
        messages
      end

      def to_h
        {
          event: "context_budget_plan",
          window: window,
          reserve_tokens: reserve_tokens,
          max_allocatable: (window * MAX_ALLOC_RATIO).floor,
          total_tokens: total_tokens,
          conversation_messages: conversation_messages.size,
          utilization_pct: (total_tokens.to_f / window * 100).round(2),
          slots: slots.map(&:to_h)
        }
      end

      private

      def slot_content(name)
        slot = @slots.find { |s| s.name == name }
        slot ? slot.content : ""
      end

      def validate!
        max_alloc = (@window * MAX_ALLOC_RATIO).floor
        if @total_tokens > max_alloc
          raise Atlas::Types::ValidationError,
                "budget plan exceeds #{MAX_ALLOC_RATIO * 100}% of window " \
                "(#{@total_tokens} > #{max_alloc})"
        end

        allocated_budget = @slots.sum(&:budget)
        if allocated_budget + @reserve_tokens > @window
          raise Atlas::Types::ValidationError,
                "slot budgets + reserve exceed context window"
        end

        true
      end
    end
  end
end
