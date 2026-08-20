# frozen_string_literal: true

module Atlas
  module Context
    class BuildContext
      include Atlas::Types::ResultMixin

      DEFAULT_WINDOW = 32_000
      RESERVE_RATIO = BudgetPlan::RESERVE_RATIO

      DEFAULT_SLOTS = {
        system: { budget: 4_000, policy: :keep },
        mission: { budget: 2_000, policy: :keep },
        project_memory: { budget: 3_000, policy: :summarize },
        decisions: { budget: 2_000, policy: :summarize },
        relevant_files: { budget: 8_000, policy: :drop },
        tool_results: { budget: 7_000, policy: :summarize }
      }.freeze

      def initialize(
        token_counter: HeuristicTokenCounter.new,
        recall_memory: nil,
        decisions_recall: nil,
        blackboard_snapshot: nil,
        mission_summary: nil,
        system_prompt: nil,
        slots: DEFAULT_SLOTS,
        summarizer: nil
      )
        @token_counter = token_counter
        @recall_memory = recall_memory || ->(query:, limit:) { [] }
        @decisions_recall = decisions_recall
        @blackboard_snapshot = blackboard_snapshot || -> { {} }
        @mission_summary = mission_summary || -> { "" }
        @system_prompt = system_prompt
        @slots = slots
        @summarizer = summarizer
      end

      def call(window: DEFAULT_WINDOW, system_role: nil, conversation: nil, memory_query: nil)
        reserve_tokens = (window * RESERVE_RATIO).floor
        slot_objects = @slots.map do |name, cfg|
          Slot.new(name: name, budget: cfg[:budget], policy: cfg[:policy], summarizer: @summarizer)
        end

        pack_slot!(slot_objects, :system, system_content(system_role), tier: :system)
        pack_slot!(slot_objects, :mission, @mission_summary.call.to_s, tier: :mission)
        pack_slot!(slot_objects, :project_memory, project_memory_content(memory_query))
        pack_slot!(slot_objects, :decisions, decisions_content)
        pack_slot!(slot_objects, :relevant_files, relevant_files_content(conversation))
        pack_slot!(slot_objects, :tool_results, tool_results_content(conversation))

        convo_msgs = conversation_messages(conversation)
        plan = BudgetPlan.new(
          window: window,
          slots: slot_objects,
          reserve_tokens: reserve_tokens,
          conversation_messages: convo_msgs
        )
        success(plan)
      rescue Atlas::Types::ValidationError => e
        failure(e)
      end

      private

      def pack_slot!(slots, name, content, tier: nil)
        slot = slots.find { |s| s.name == name }
        return unless slot

        if tier
          @token_counter.count(content, tier: tier)
          slot.pack!(content, counter: counting_proxy(tier))
        else
          slot.pack!(content, counter: @token_counter)
        end
      end

      def counting_proxy(tier)
        counter = @token_counter
        chars_per_token = counter.chars_per_token
        Object.new.tap do |proxy|
          proxy.define_singleton_method(:count) { |text| counter.count(text, tier: tier) }
          proxy.define_singleton_method(:chars_per_token) { chars_per_token }
        end
      end

      def system_content(system_role)
        base = @system_prompt || "Atlas agent runtime"
        role = system_role ? "role: #{system_role}" : nil
        [base, role].compact.join("\n")
      end

      def project_memory_content(query)
        hits = @recall_memory.call(query: query || "", limit: 20)
        hits.map { |hit| hit[:content] || hit["content"] }.join("\n")
      end

      def decisions_content
        recalled = @decisions_recall&.call(query: "", limit: 10) || []
        recalled_lines = recalled.map do |d|
          summary = d[:summary] || d["summary"]
          rationale = d[:rationale] || d["rationale"]
          [summary, rationale].compact.join(" — ")
        end

        snapshot = @blackboard_snapshot.call
        board_decisions = snapshot["decisions"] || snapshot[:decisions] || {}
        board_lines = board_decisions.map do |key, meta|
          value = meta.is_a?(Hash) && meta.key?("value") ? meta["value"] : meta
          "#{key}: #{value}"
        end

        (recalled_lines + board_lines).join("\n")
      end

      def relevant_files_content(conversation)
        extract_blocks(conversation, roles: %i[user assistant]).join("\n")
      end

      def tool_results_content(conversation)
        blocks = extract_blocks(conversation, roles: [:tool])
        blocks.each_slice(2).map { |pair| pair.join("\n---\n") }.join("\n\n")
      end

      def extract_blocks(conversation, roles:)
        return [] unless conversation

        messages = conversation.respond_to?(:messages) ? conversation.messages : conversation
        Array(messages).select { |m| roles.include?(m[:role]) }.map { |m| m[:content].to_s }
      end

      def conversation_messages(conversation)
        return [] unless conversation

        messages = conversation.respond_to?(:messages) ? conversation.messages : conversation
        Array(messages).select { |m| %i[user assistant].include?(m[:role]) }
      end
    end
  end
end
