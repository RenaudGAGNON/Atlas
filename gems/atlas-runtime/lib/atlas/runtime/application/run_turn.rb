# frozen_string_literal: true

require "json"

module Atlas
  module Runtime
    class RunTurn
      include Atlas::Types::ResultMixin

      MAX_TOOL_ROUNDS = 10

      def initialize(
        llm_provider:,
        tool_registry:,
        event_store: nil,
        execute_tools: nil,
        interrupt_registry: nil,
        model: "gpt-4o-mini",
        context_builder: nil,
        context_window: 32_000,
        on_turn_registered: nil,
        reload_subscriber: nil,
        budget_guard: nil,
        budget_state: nil
      )
        @llm_provider = llm_provider
        @tool_registry = tool_registry
        @event_store = event_store
        @execute_tools = execute_tools || ExecuteTools.new
        @interrupt_registry = interrupt_registry
        @model = model
        @context_builder = context_builder
        @context_window = context_window
        @on_turn_registered = on_turn_registered
        @reload_subscriber = reload_subscriber
        @budget_guard = budget_guard
        @budget_state = budget_state
      end

      def call(session_id:, user_message:, conversation: nil, tools: [], system_role: nil)
        @reload_subscriber&.drain_between_turns!
        conversation ||= Conversation.new(session_id: session_id)
        turn = Turn.new(session_id: session_id, user_message: user_message)
        register_active_turn(turn)

        result = execute_turn(turn, conversation, tools, system_role)
        success(result)
      rescue InterruptTurnError
        turn&.state_machine&.transition!(:interrupted) if turn&.state_machine&.calling_llm?
        failure(:interrupted)
      rescue Atlas::Types::BudgetExceededError => e
        failure(e)
      rescue IllegalTransitionError => e
        failure(e)
      rescue StandardError => e
        failure(e)
      ensure
        unregister_active_turn(turn&.id)
      end

      private

      def execute_turn(turn, conversation, tools, system_role)
        transition!(turn, :begin_turn)
        conversation.append_user(turn.user_message)

        messages = build_messages(conversation, system_role)
        transition!(turn, :context_assembled)

        tool_round = 0
        loop do
          raise Atlas::Types::ValidationError, "max tool rounds exceeded" if tool_round > MAX_TOOL_ROUNDS

          response = call_llm(turn, messages, tools)
          transition!(turn, :stream_complete)

          content = response[:content].to_s
          tool_calls = response[:tool_calls] || []

          if tool_calls.any?
            transition!(turn, :tool_calls_parsed)
            turn.increment_tool_round!
            tool_round += 1

            tool_result = @execute_tools.call(tool_calls: tool_calls, tool_registry: @tool_registry)
            if tool_result.failure?
              transition!(turn, :tools_failed) if turn.state_machine.can_transition?(:tools_failed)
              raise tool_result.failure
            end

            conversation.append_assistant(content) unless content.empty?
            conversation.append_tool_results(tool_result.value!)
            messages = build_messages(conversation, system_role)

            transition!(turn, :tools_executed)
            next
          end

          transition!(turn, :response_ready)
          conversation.append_assistant(content)
          turn.complete!(assistant_message: content)
          transition!(turn, :turn_persisted)
          conversation.record_turn(turn)

          publish_turn_completed(turn, content)

          return {
            turn_id: turn.id,
            session_id: turn.session_id,
            assistant_message: content,
            tool_rounds: turn.tool_rounds,
            messages: conversation.messages
          }
        end
      end

      def call_llm(turn, messages, tools)
        enforce_budget_guard!

        llm_payload = apply_plugin_hook(
          :pre_llm_call,
          { messages: messages, tools: tools, model: @model }
        )
        messages = llm_payload[:messages] || messages
        tools = llm_payload[:tools] || tools

        formatted_tools = apply_plugin_hook(:format_tools_for_prompt, { tools: tools })
        tools_for_llm = formatted_tools[:formatted_tools] ? tools : tools

        deltas = []

        response = @llm_provider.complete(
          messages: messages,
          model: @model,
          tools: tools_for_llm,
          stream: true
        ) do |delta|
          if request_id_delta?(delta)
            turn.request_id = delta[:request_id] || delta["request_id"]
            next
          end
          deltas << delta
        end

        turn.request_id ||= response[:request_id] if response.is_a?(Hash)
        response = synthesize_response(deltas) if response.nil? && deltas.any?
        response ||= { content: "", tool_calls: [] }

        parsed = apply_plugin_hook(:parse_tool_calls, response)
        tool_calls = parsed[:tool_calls] || response[:tool_calls] || []
        tool_calls.any? ? parsed.merge(tool_calls: tool_calls) : response
      end

      def request_id_delta?(delta)
        delta.is_a?(Hash) && (delta[:type] == :request_id || delta["type"] == "request_id")
      end

      def enforce_budget_guard!
        return unless @budget_guard

        guard = @budget_guard.call(budget_state: { tokens: budget_tokens }, estimate: 500)
        return if guard.success?

        raise Atlas::Types::BudgetExceededError, budget_guard_message(guard.failure)
      end

      def budget_tokens
        return 0 unless @budget_state

        if @budget_state.respond_to?(:consumed)
          @budget_state.consumed
        else
          @budget_state[:tokens] || @budget_state["tokens"] || 0
        end
      end

      def budget_guard_message(failure)
        if failure.respond_to?(:text_content)
          failure.text_content
        else
          failure.to_s
        end
      end

      def apply_plugin_hook(hook, payload)
        return payload unless defined?(Atlas::Plugin)

        Atlas::Plugin.registry.run_hook(hook, payload)
      rescue StandardError
        payload
      end

      def synthesize_response(deltas)
        parser = SseToolCallParser.new
        content_parts = []

        deltas.each do |delta|
          chunk = delta.is_a?(Hash) ? delta : JSON.parse(delta, symbolize_names: true)
          if chunk[:type] == :content
            content_parts << chunk[:text].to_s
          else
            parser.feed(chunk)
          end
        rescue JSON::ParserError
          content_parts << delta.to_s
        end

        {
          content: content_parts.join,
          tool_calls: parser.tool_calls,
          request_id: parser.request_id
        }
      end

      def build_messages(conversation, system_role)
        if @context_builder
          plan_result = @context_builder.call(
            window: @context_window,
            system_role: system_role,
            conversation: conversation
          )
          raise plan_result.failure if plan_result.failure?

          plan = plan_result.value!
          log_budget_plan(plan)
          record_budget_plan(plan)
          return plan.to_messages
        end

        messages = []
        messages << { role: :system, content: "role: #{system_role}".freeze } if system_role
        messages.concat(conversation.messages)
        messages
      end

      def log_budget_plan(plan)
        return unless plan.respond_to?(:to_h)

        warn JSON.generate(plan.to_h)
      end

      def record_budget_plan(plan)
        return unless defined?(Atlas::Context::BudgetSessionStore)

        Atlas::Context::BudgetSessionStore.record(plan)
      end

      def transition!(turn, event)
        record = turn.state_machine.transition!(event)
        append_event(turn, record)
      end

      def append_event(turn, record)
        return unless @event_store

        event = Events::StateTransitioned.new(
          session_id: turn.session_id,
          turn_id: turn.id,
          from_state: record[:from],
          to_state: record[:to],
          trigger: record[:event]
        )
        @event_store.append(event)
      end

      def publish_turn_completed(turn, content)
        return unless @event_store.respond_to?(:publish_domain_event)

        @event_store.publish_domain_event(
          Atlas::Events::TurnCompleted.new(
            session_id: turn.session_id,
            turn_number: turn.tool_rounds + 1,
            summary: content[0, 200]
          )
        )
      end

      def register_active_turn(turn)
        @on_turn_registered&.call(turn.id)
        return unless @interrupt_registry

        @interrupt_registry.register(
          turn.id,
          turn: turn,
          llm_provider: @llm_provider,
          fiber: Fiber.current,
          thread: Thread.current
        )
      end

      def unregister_active_turn(turn_id)
        return unless @interrupt_registry && turn_id

        @interrupt_registry.unregister(turn_id)
      end
    end
  end
end
