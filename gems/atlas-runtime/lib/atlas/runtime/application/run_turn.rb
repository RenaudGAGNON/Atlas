# frozen_string_literal: true

require "json"

module Atlas
  module Runtime
    class RunTurn
      include Atlas::Types::ResultMixin

      DEFAULT_MAX_TOOL_ROUNDS = 10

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
        budget_state: nil,
        hook_runner: nil,
        max_tool_rounds: nil,
        stop_when: nil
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
        @hook_runner = hook_runner || default_hook_runner
        @max_tool_rounds = resolve_max_tool_rounds(max_tool_rounds)
        @stop_when = stop_when
      end

      def call(session_id:, user_message:, conversation: nil, tools: [], system_role: nil, team: nil, on_delta: nil, model: nil, llm_provider: nil)
        @reload_subscriber&.drain_between_turns!
        conversation ||= Conversation.new(session_id: session_id)
        turn = Turn.new(session_id: session_id, user_message: user_message)
        register_active_turn(turn, llm_provider: llm_provider)

        previous_model = @model
        previous_provider = @llm_provider
        @model = model if model
        @llm_provider = llm_provider if llm_provider

        result = SpanContext.with_child(kind: "agent", session_id: session_id, team: team, role: system_role) do |agent_span|
          agent_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          payload = SpanContext.with_child(kind: "turn", session_id: session_id, team: team, role: system_role) do |span|
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            previous_store = nil
            previous_turn = nil
            previous_session = nil
            previous_store = Thread.current[:atlas_event_store]
            previous_turn = Thread.current[:atlas_turn_id]
            previous_session = Thread.current[:atlas_session_id]
            Thread.current[:atlas_event_store] = @event_store
            Thread.current[:atlas_turn_id] = turn.id
            Thread.current[:atlas_session_id] = session_id
            log_isolation_context(turn, system_role, team)
            emit_session_hook("session_start", session_id, system_role)
            turn_payload = execute_turn(turn, conversation, tools, system_role, on_delta: on_delta)
            record_span(turn, span, started)
            turn_payload
          ensure
            Thread.current[:atlas_event_store] = previous_store
            Thread.current[:atlas_turn_id] = previous_turn
            Thread.current[:atlas_session_id] = previous_session
          end
          record_child_span(turn, agent_span, agent_started, extra: { model: @model })
          payload
        end
        success(result)
      rescue StandardError => e
        case e
        when Atlas::Types::BudgetExceededError
          failure(e)
        else
          handle_run_error(e, turn)
        end
      ensure
        @model = previous_model if model
        @llm_provider = previous_provider if llm_provider
        emit_session_hook("session_end", session_id, system_role)
        unregister_active_turn(turn&.id)
      end

      private

      def resolve_max_tool_rounds(override)
        return override.to_i if override && override.to_i.positive?

        env = ENV.fetch("ATLAS_MAX_TOOL_ROUNDS", nil)
        return env.to_i if env && env.to_i.positive?

        yaml = ToolsConfig.load
        value = yaml[:max_rounds] || yaml["max_rounds"]
        return value.to_i if value && value.to_i.positive?

        DEFAULT_MAX_TOOL_ROUNDS
      end

      def handle_run_error(error, turn)
        case error.class.name
        when "Atlas::Runtime::InterruptTurnError"
          turn&.state_machine&.transition!(:interrupted) if turn&.state_machine&.calling_llm?
          failure(:interrupted)
        when "Atlas::Runtime::IllegalTransitionError"
          failure(error)
        else
          failure(error)
        end
      end

      def execute_turn(turn, conversation, tools, system_role, on_delta: nil)
        transition!(turn, :begin_turn)
        conversation.append_user(turn.user_message)
        log_session(turn, "user", { content: turn.user_message })

        messages = build_messages(conversation, system_role)
        log_context_messages(turn, messages)
        transition!(turn, :context_assembled)

        tool_round = 0
        loop do
          raise Atlas::Types::ValidationError, "max tool rounds exceeded" if tool_round > @max_tool_rounds

          response = call_llm(turn, messages, tools, on_delta: on_delta)
          transition!(turn, :stream_complete)

          content = response[:content].to_s
          tool_calls = response[:tool_calls] || []
          log_llm_outcome(turn, response, content, tool_calls)

          if tool_calls.any?
            transition!(turn, :tool_calls_parsed)
            turn.increment_tool_round!
            tool_round += 1

            tool_result = execute_tool_round(turn, tool_calls)
            if tool_result.failure?
              transition!(turn, :tools_failed) if turn.state_machine.can_transition?(:tools_failed)
              raise tool_result.failure
            end

            conversation.append_assistant(content) unless content.empty?
            conversation.append_tool_results(tool_result.value!)
            messages = build_messages(conversation, system_role)

            transition!(turn, :tools_executed)

            if @stop_when&.call(conversation, tool_round)
              return finalize_without_tools(turn, conversation, messages, system_role, on_delta: on_delta)
            end

            next
          end

          transition!(turn, :response_ready)
          conversation.append_assistant(content)
          turn.complete!(assistant_message: content)
          transition!(turn, :turn_persisted)
          conversation.record_turn(turn)

          publish_turn_completed(turn, content)
          log_session(turn, "assistant", { content: content, final: true })

          return {
            turn_id: turn.id,
            session_id: turn.session_id,
            assistant_message: content,
            tool_rounds: turn.tool_rounds,
            messages: conversation.messages
          }
        end
      end

      def finalize_without_tools(turn, conversation, messages, system_role, on_delta: nil)
        nudge = {
          role: "user",
          content: "Deliverables are present. Reply with a brief confirmation and do not call any more tools."
        }
        nudged = messages + [nudge]
        response = call_llm(turn, nudged, [], on_delta: on_delta)
        transition!(turn, :stream_complete)
        content = response[:content].to_s
        transition!(turn, :response_ready)
        conversation.append_assistant(content)
        turn.complete!(assistant_message: content)
        transition!(turn, :turn_persisted)
        conversation.record_turn(turn)
        publish_turn_completed(turn, content)
        {
          turn_id: turn.id,
          session_id: turn.session_id,
          assistant_message: content,
          tool_rounds: turn.tool_rounds,
          messages: conversation.messages,
          stopped_early: true
        }
      end

      def call_llm(turn, messages, tools, on_delta: nil)
        enforce_budget_guard!
        # BuildContext flattens tool results into a system slot and keeps only
        # user/assistant in conversation_messages. After a tool round with
        # intermediate assistant text, the next request would end on a model
        # turn — Google/Gemini via OpenRouter reject that (HTTP 400).
        messages = ensure_completion_ends_with_user(messages)

        SpanContext.with_child(kind: "llm_round", session_id: turn.session_id, team: nil, role: nil) do |span|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = call_llm_inner(turn, messages, tools, on_delta: on_delta)
          tokens_est = estimate_tokens(messages, response)
          record_child_span(turn, span, started, extra: {
            model: @model,
            tool_call_count: Array(response[:tool_calls]).length,
            tokens_est: tokens_est
          })
          response
        end
      end

      # Providers that route to Gemini (and similar) reject completions whose
      # last dialog turn is assistant. Append a short user continuation cue.
      def ensure_completion_ends_with_user(messages)
        msgs = Array(messages)
        last_dialog = msgs.reverse.find do |message|
          role = (message[:role] || message["role"]).to_s
          %w[user assistant].include?(role)
        end
        return msgs if last_dialog.nil?
        return msgs if (last_dialog[:role] || last_dialog["role"]).to_s == "user"

        msgs + [{
          role: :user,
          content: "Continue from the tool results in context. Reply or call more tools as needed."
        }]
      end

      # Executes N tool_calls from one LLM response under a shared tool_round span
      # so per-tool children share the same parent_span_id (EPIC-44).
      def execute_tool_round(turn, tool_calls)
        SpanContext.with_child(kind: "tool_round", session_id: turn.session_id, team: nil, role: nil) do |span|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = @execute_tools.call(tool_calls: tool_calls, tool_registry: @tool_registry)
          results = result.success? ? Array(result.value!) : []
          successes = results.count { |r| r[:success] }
          record_child_span(turn, span, started, extra: {
            tool_call_count: tool_calls.length,
            tool_names: tool_calls.map { |c| (c[:name] || c["name"]).to_s },
            tool_successes: successes,
            tool_failures: results.length - successes
          })
          result
        end
      end

      def call_llm_inner(turn, messages, tools, on_delta: nil)
        llm_payload = apply_plugin_hook(
          :pre_llm_call,
          { messages: messages, tools: tools, model: @model }
        )
        messages = llm_payload[:messages] || messages
        tools = llm_payload[:tools] || tools

        formatted_tools = apply_plugin_hook(:format_tools_for_prompt, { tools: tools })
        tools_for_llm = formatted_tools[:formatted_tools] ? tools : tools

        deltas = []
        reveal_stream = reveal_stream_handler(on_delta)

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
          reveal_stream.call(delta)
        end

        turn.request_id ||= response[:request_id] if response.is_a?(Hash)
        response = synthesize_response(deltas) if response.nil? && deltas.any?
        response ||= { content: "", tool_calls: [] }
        response = reveal_llm_response(response)

        parsed = apply_plugin_hook(:parse_tool_calls, response)
        tool_calls = parsed[:tool_calls] || response[:tool_calls] || []
        tool_calls.any? ? parsed.merge(tool_calls: tool_calls) : response
      end

      def reveal_llm_response(response)
        return response unless response.is_a?(Hash)
        return response unless defined?(Atlas::Runtime::PostLlmReveal)

        PostLlmReveal.call(response)
      end

      def reveal_stream_handler(on_delta)
        return ->(delta) { on_delta&.call(delta) } unless on_delta
        return ->(delta) { on_delta.call(delta) } unless defined?(Atlas::Runtime::PostLlmReveal)

        accumulated = +""
        lambda do |delta|
          text = stream_content_text(delta)
          if text.empty?
            on_delta.call(delta)
          else
            accumulated << text
            on_delta.call(
              type: :content_snapshot,
              text: PostLlmReveal.reveal_text(accumulated)
            )
          end
        end
      end

      def stream_content_text(delta)
        return "" unless delta.is_a?(Hash)

        if delta[:type] == :content || delta["type"] == "content"
          return (delta[:text] || delta["text"]).to_s
        end

        piece = delta.dig("choices", 0, "delta") || delta.dig(:choices, 0, :delta) || {}
        (piece["content"] || piece[:content]).to_s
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
        if @hook_runner.respond_to?(:run_plugin_hook)
          result = @hook_runner.run_plugin_hook(hook, payload)
          return result if result.is_a?(Hash)

          return payload
        end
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

      def register_active_turn(turn, llm_provider: nil)
        @on_turn_registered&.call(turn.id)
        return unless @interrupt_registry

        @interrupt_registry.register(
          turn.id,
          turn: turn,
          llm_provider: llm_provider || @llm_provider,
          fiber: Fiber.current,
          thread: Thread.current
        )
      end

      def unregister_active_turn(turn_id)
        return unless @interrupt_registry && turn_id

        @interrupt_registry.unregister(turn_id)
      end

      def record_span(turn, span, started_at)
        record_child_span(turn, span, started_at)
      end

      def record_child_span(turn, span, started_at, extra: {})
        return unless @event_store

        duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).to_i
        event = Events::SpanRecorded.new(
          session_id: turn.session_id,
          turn_id: turn.id,
          kind: span.kind,
          duration_ms: duration_ms,
          trace_id: span.trace_id,
          span_id: span.span_id,
          parent_span_id: span.parent_span_id,
          team: span.team,
          role: span.role,
          model: extra[:model]&.to_s,
          tool_call_count: extra[:tool_call_count],
          tokens_est: extra[:tokens_est],
          tool_name: extra[:tool_name]&.to_s,
          tool_names: extra[:tool_names]&.map(&:to_s),
          tool_successes: extra[:tool_successes],
          tool_failures: extra[:tool_failures]
        )
        @event_store.append(event)
        export_span(span, duration_ms, extra)
      end

      def estimate_tokens(messages, response)
        usage = response.is_a?(Hash) && (response[:usage] || response["usage"])
        counted = count_usage_tokens(usage)
        return counted if counted.positive?

        text = Array(messages).map { |m| m[:content] || m["content"] }.join
        text += response[:content].to_s if response.is_a?(Hash)
        (text.bytesize / 4.0).ceil
      end

      def count_usage_tokens(usage)
        return 0 unless usage.is_a?(Hash)

        prompt = (usage[:prompt_tokens] || usage["prompt_tokens"]).to_i
        completion = (usage[:completion_tokens] || usage["completion_tokens"]).to_i
        cached = usage.dig(:prompt_tokens_details, :cached_tokens) ||
                 usage.dig("prompt_tokens_details", "cached_tokens") ||
                 usage[:cache_read_tokens] || usage["cache_read_tokens"]
        reasoning = usage[:reasoning_tokens] || usage["reasoning_tokens"] ||
                    usage.dig(:completion_tokens_details, :reasoning_tokens) ||
                    usage.dig("completion_tokens_details", "reasoning_tokens")
        billed = prompt + completion + cached.to_i + reasoning.to_i
        total = (usage[:total_tokens] || usage["total_tokens"]).to_i
        [billed, total].max
      end

      def export_span(span, duration_ms, extra)
        exporter = Thread.current[:atlas_span_exporter]
        return unless exporter

        exporter.export(
          span: {
            kind: span.kind,
            duration_ms: duration_ms,
            trace_id: span.trace_id,
            span_id: span.span_id,
            parent_span_id: span.parent_span_id,
            team: span.team,
            role: span.role
          }.merge(extra)
        )
      rescue StandardError
        nil
      end

      def emit_session_hook(event, session_id, system_role)
        @hook_runner&.emit(event: event, payload: { session_id: session_id, role: system_role })
      rescue StandardError
        nil
      end

      def session_log
        return nil unless @event_store

        @session_log ||= SessionLogRecorder.new(event_store: @event_store)
      end

      def log_session(turn, source, payload)
        session_log&.append(
          session_id: turn.session_id,
          turn_id: turn.id,
          source: source,
          payload: payload,
          parent_span_id: SpanContext.current&.span_id
        )
      end

      def log_isolation_context(turn, system_role, team)
        isolation = Thread.current[:atlas_isolation]
        return unless isolation.is_a?(Hash)

        log_session(
          turn,
          "security",
          isolation.merge(
            "agent_id" => Thread.current[:atlas_agent_id],
            "role" => system_role,
            "team" => team,
            "session_id" => turn.session_id
          )
        )
      end

      def log_context_messages(turn, messages)
        Array(messages).each do |msg|
          role = (msg[:role] || msg["role"]).to_s
          content = msg[:content] || msg["content"]
          next if content.to_s.empty?

          case role
          when "system", "System", ":system"
            log_session(turn, "system_prompt", { content: content.to_s, role: "system" })
          when "user"
            # user already logged at turn start; skip duplicates from conversation rebuild
            next
          end
        end

        # Skills packed into context (if any system-like skill injection markers)
        Array(messages).each do |msg|
          content = (msg[:content] || msg["content"]).to_s
          next unless content.include?("SKILL.md") || content.match?(/\bskill:/i)

          log_session(turn, "context:skills", {
            content: content[0, 2000],
            tokens_est: (content.bytesize / 4.0).ceil
          })
        end
      end

      def log_llm_outcome(turn, response, content, tool_calls)
        unless content.empty?
          log_session(turn, "assistant", {
            content: content,
            intermediate: tool_calls.any?,
            tool_call_count: tool_calls.length
          })
        end

        if tool_calls.any?
          log_session(turn, "llm_tool_calls", {
            tool_calls: tool_calls.map { |c|
              { id: c[:id] || c["id"], name: c[:name] || c["name"], arguments: c[:arguments] || c["arguments"] }
            }
          })
        end

        usage = response.is_a?(Hash) && (response[:usage] || response["usage"])
        return unless usage.is_a?(Hash)

        reasoning = usage[:reasoning_tokens] || usage["reasoning_tokens"] ||
                    usage.dig(:completion_tokens_details, :reasoning_tokens) ||
                    usage.dig("completion_tokens_details", "reasoning_tokens")
        log_session(turn, "usage", {
          prompt_tokens: usage[:prompt_tokens] || usage["prompt_tokens"],
          completion_tokens: usage[:completion_tokens] || usage["completion_tokens"],
          total_tokens: usage[:total_tokens] || usage["total_tokens"],
          reasoning_tokens: reasoning,
          model: @model
        })
        return unless reasoning.to_i.positive? || response[:reasoning] || response["reasoning"]

        log_session(turn, "reasoning", {
          reasoning_tokens: reasoning,
          content: (response[:reasoning] || response["reasoning"]).to_s[0, 4000]
        })
      end

      def default_hook_runner
        return unless defined?(Atlas::Tools::CompositeHookRunner)

        script = Atlas::Tools::ScriptHookRunner.load_default if defined?(Atlas::Tools::ScriptHookRunner)
        plugin_hooks = lambda do |hook, payload|
          if hook.to_sym == :pre_llm_call && defined?(Atlas::Runtime::PreLlmRedaction)
            payload = Atlas::Runtime::PreLlmRedaction.call(payload)
            if payload[:privacy_redacted] || payload["privacy_redacted"]
              log_privacy_redaction(payload)
            end
          end
          next payload unless defined?(Atlas::Plugin)

          Atlas::Plugin.registry.run_hook(hook, payload)
        end
        Atlas::Tools::CompositeHookRunner.new(
          script_runner: script || Atlas::Tools::NoopHookRunner.new,
          plugin_hooks: plugin_hooks
        )
      rescue StandardError
        return unless defined?(Atlas::Tools::NoopHookRunner)

        Atlas::Tools::NoopHookRunner.new
      end

      def log_privacy_redaction(payload)
        sid = Thread.current[:atlas_session_id]
        return unless sid && @event_store

        SessionLogRecorder.new(event_store: @event_store).append(
          session_id: sid,
          turn_id: Thread.current[:atlas_turn_id],
          source: "privacy:redaction",
          payload: {
            applied: true,
            message_count: Array(payload[:messages] || payload["messages"]).length
          }
        )
      rescue StandardError
        nil
      end
    end
  end
end
