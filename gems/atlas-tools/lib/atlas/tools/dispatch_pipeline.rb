# frozen_string_literal: true

module Atlas
  module Tools
    class DispatchPipeline
      def initialize(
        tools:,
        granted:,
        policy_gate:,
        capability_context:,
        shell_approval:,
        hook_runner:,
        guardrails:,
        current_context:
      )
        @tools = tools
        @granted = granted
        @policy_gate = policy_gate
        @capability_context = capability_context
        @shell_approval = shell_approval
        @hook_runner = hook_runner
        @guardrails = guardrails
        @current_context = current_context
      end

      def call(name, arguments)
        definition = @tools[name.to_s]
        return Atlas::Response.denied("unknown tool: #{name}") unless definition

        missing = definition.capabilities - @granted.to_a
        return capability_denied(missing) if missing.any?

        normalized = ParamAliases.apply(normalize(arguments))
        validation = definition.schema.call(normalized)
        unless validation.success?
          required = Array(definition.json_schema.dig("required")).join(", ")
          detail = validation.errors.to_h
          return Atlas::Response.validation_failed(
            "Invalid arguments for #{name}: expected keys [#{required}]. Got #{normalized.keys.sort.join(', ')}",
            details: detail
          )
        end

        params = validation.to_h
        hook = emit_pre(name, params)
        return Atlas::Response.denied("hook denied: #{hook.reason}") if hook.deny?

        params = hook.params || params if hook.modify? || hook.params
        params = resolve_secrets(params)
        if name.to_s == "shell"
          shell_hook = @hook_runner.emit(event: "before_shell_execution", payload: { tool: name, params: params })
          return Atlas::Response.denied("hook denied: #{shell_hook.reason}") if shell_hook.deny?

          params = shell_hook.params || params
        end
        guard = @guardrails.check_input(tool: name, params: params, context: @current_context)
        return Atlas::Response.denied("guardrail: #{guard.reason}") unless guard.ok

        policy_result = apply_policy(name, definition, params)
        return policy_result if policy_result

        execute(definition, params)
      rescue StandardError => e
        failed = Atlas::Response.build do |r|
          r.text e.message
          r.code Atlas::Response::Codes::PARTIAL, details: { error_class: e.class.name }
        end
        emit_post(name, params, failed, failure: true)
        failed
      end

      private

      def capability_denied(missing)
        Atlas::Response.build do |r|
          r.text "Missing capabilities: #{missing.join(', ')}"
          r.code Atlas::Response::Codes::TOOL_DENIED, details: { missing: missing }
        end
      end

      def emit_pre(name, params)
        @hook_runner.emit(event: "pre_tool_use", payload: { tool: name, params: params })
      end

      def emit_post(name, params, response, failure: false)
        event = if failure || response.code.to_s != "SUCCESS"
                  "post_tool_use_failure"
                elsif name.to_s == "shell"
                  "after_shell_execution"
                else
                  "post_tool_use"
                end
        @hook_runner.emit(event: event, payload: { tool: name, params: params, code: response.code })
      rescue StandardError
        nil
      end

      def apply_policy(name, definition, params)
        policy = @policy_gate.evaluate(
          action: name.to_s,
          capabilities: definition.capabilities,
          context: @capability_context,
          params: params
        )
        case policy.decision
        when :deny
          Atlas::Response.denied("policy denied: #{policy.reason}")
        when :require_approval
          approved = @shell_approval.approve?(
            command: "tool:#{name}",
            context: {
              digest: policy.action_digest,
              action_digest: policy.action_digest,
              params: params,
              tool: name.to_s,
              surface: @capability_context.surface.to_s,
              role: @capability_context.role.to_s
            }
          )
          unless approved
            request_id = @shell_approval.respond_to?(:last_request_id) ? @shell_approval.last_request_id : nil
            msg = if request_id
                    "Approval required for #{name} (request #{request_id}). " \
                      "Approve in Operator → Approvals (or `atlas approve resolve #{request_id} approve`), then retry."
                  else
                    "approval required: #{policy.reason}"
                  end
            return Atlas::Response.build do |r|
              r.text msg
              r.code Atlas::Response::Codes::TOOL_DENIED, details: {
                approval_request_id: request_id,
                action_digest: policy.action_digest,
                reason: policy.reason
              }
            end
          end
          @policy_action_digest = policy.action_digest
          nil
        else
          @policy_action_digest = nil
          nil
        end
      end

      def execute(definition, params)
        if defined?(Atlas::Runtime::SpanContext)
          Atlas::Runtime::SpanContext.with_child(kind: "tool") do |span|
            started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            log_tool_io(definition, params, phase: "input")
            response = execute_inner(definition, params)
            duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).to_i
            log_tool_io(definition, params, phase: "output", response: response, duration_ms: duration_ms)
            record_tool_span(span, started, definition.name, response)
            response
          end
        else
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          log_tool_io(definition, params, phase: "input")
          response = execute_inner(definition, params)
          duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).to_i
          log_tool_io(definition, params, phase: "output", response: response, duration_ms: duration_ms)
          response
        end
      end

      def execute_inner(definition, params)
        ctx = ExecutionContext.new(
          cwd: @current_context.cwd,
          memory_store: @current_context.memory_store,
          todos: @current_context.todos,
          shell_approval: @shell_approval,
          session_id: @current_context.session_id,
          team_id: @current_context.team_id,
          role: @current_context.role,
          subagent_depth: @current_context.subagent_depth,
          blackboard: @current_context.blackboard,
          trace_id: @current_context.trace_id,
          parent_span_id: @current_context.parent_span_id,
          escalate_count: @current_context.escalate_count,
          delegation_bus: @current_context.delegation_bus,
          path_policy: @current_context.path_policy || @guardrails.path_policy,
          allow_hosts: (@current_context.allow_hosts.empty? ? @guardrails.allow_hosts : @current_context.allow_hosts),
          spawn_budget: @current_context.spawn_budget,
          sandbox_runner: @current_context.sandbox_runner,
          security_profile: @current_context.security_profile,
          credential_broker: @current_context.credential_broker,
          network_env: @current_context.network_env,
          taint_tracker: @current_context.taint_tracker,
          policy_action_digest: @policy_action_digest || @current_context.policy_action_digest
        )
        response = definition.executor.call(**params, ctx: ctx)
        if %w[invoke_subagent].include?(definition.name.to_s) && response_ok?(response)
          @current_context.increment_subagent_spawn!
        end
        output = @guardrails.check_output(response)
        response = Atlas::Response.denied("guardrail: #{output.reason}") unless output.ok
        emit_post(definition.name, params, response)
        response
      end

      def response_ok?(response)
        code = response.respond_to?(:code) ? response.code.to_s : ""
        code.empty? || code == "SUCCESS" || code == Atlas::Response::Codes::SUCCESS.to_s
      rescue StandardError
        true
      end

      def record_tool_span(span, started_at, tool_name, response)
        store = Thread.current[:atlas_event_store]
        return unless store && defined?(Atlas::Runtime::Events::SpanRecorded)

        duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).to_i
        session_id = @current_context.session_id || span.trace_id
        turn_id = Thread.current[:atlas_turn_id]
        turn_id = turn_id.to_s.empty? ? "tool" : turn_id.to_s
        store.append(
          Atlas::Runtime::Events::SpanRecorded.new(
            session_id: session_id.to_s,
            turn_id: turn_id,
            kind: "tool",
            duration_ms: duration_ms,
            trace_id: span.trace_id,
            span_id: span.span_id,
            parent_span_id: span.parent_span_id,
            team: span.team || @current_context.team_id,
            role: span.role || @current_context.role,
            tool_name: tool_name.to_s,
            tool_successes: response_ok?(response) ? 1 : 0,
            tool_failures: response_ok?(response) ? 0 : 1
          )
        )
        exporter = Thread.current[:atlas_span_exporter]
        exporter&.export(span: { kind: "tool", tool: tool_name, duration_ms: duration_ms, code: response.code })
      rescue StandardError
        nil
      end

      def normalize(arguments)
        arguments.is_a?(Hash) ? arguments : {}
      end

      def log_tool_io(definition, params, phase:, response: nil, duration_ms: nil)
        return unless defined?(Atlas::Runtime::SessionLogRecorder)

        name = definition.name.to_s
        source = "tool:#{name}"
        payload = {
          phase: phase,
          name: name,
          args: params
        }
        if phase == "output"
          payload[:duration_ms] = duration_ms
          payload[:code] = response.respond_to?(:code) ? response.code.to_s : nil
          payload[:result] = serialize_tool_response(response)
          payload[:success] = response_ok?(response)
        end

        Atlas::Runtime::SessionLogRecorder.append_current(source: source, payload: payload)

        if name == "skill" && phase == "output" && response_ok?(response)
          skill_name = (params[:name] || params["name"]).to_s
          body = payload.dig(:result, :text) || payload.dig(:result, "text") || ""
          Atlas::Runtime::SessionLogRecorder.append_current(
            source: "skill:#{skill_name.empty? ? 'unknown' : skill_name}",
            payload: {
              name: skill_name,
              tokens_est: (body.to_s.bytesize / 4.0).ceil,
              path: skill_path_for(skill_name)
            }
          )
        end

        details = response.respond_to?(:details) ? response.details : nil
        if phase == "output" && details.is_a?(Hash) && (details[:mcp] || details["mcp"])
          server = details[:server] || details["server"] || "mcp"
          Atlas::Runtime::SessionLogRecorder.append_current(
            source: "mcp:#{server}:#{name}",
            payload: {
              server: server,
              tool: name,
              args: params,
              result: payload[:result],
              duration_ms: duration_ms
            }
          )
        end
      rescue StandardError
        nil
      end

      def skill_path_for(name)
        return nil if name.to_s.empty? || !defined?(Atlas::Context::SkillCatalog)

        skill = Atlas::Context::SkillCatalog.new.discover.find { |s| s.name == name.to_s }
        skill&.path
      rescue StandardError
        nil
      end

      def resolve_secrets(params)
        broker = @current_context.respond_to?(:credential_broker) ? @current_context.credential_broker : nil
        return params unless broker

        agent_id = @current_context.respond_to?(:agent_id) ? @current_context.agent_id : nil
        session_id = Thread.current[:atlas_session_id]
        audit = lambda do |**meta|
          Atlas::Runtime::SessionLogRecorder.append_current(
            source: "secrets:mint",
            payload: meta.transform_keys(&:to_s)
          )
        rescue StandardError
          nil
        end
        SecretRefResolver.new(
          broker: broker,
          agent_id: agent_id,
          session_id: session_id,
          audit: audit
        ).resolve_params(params)
      rescue StandardError
        params
      end

      def serialize_tool_response(response)
        return nil if response.nil?

        if response.respond_to?(:text_content)
          return {
            text: response.text_content,
            code: response.respond_to?(:code) ? response.code.to_s : nil,
            details: response.respond_to?(:details) ? response.details : nil
          }
        end
        return response.to_h if response.respond_to?(:to_h)

        { text: response.to_s }
      rescue StandardError
        { text: response.to_s }
      end
    end
  end
end
