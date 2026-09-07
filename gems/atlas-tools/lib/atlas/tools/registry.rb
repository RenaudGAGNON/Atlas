# frozen_string_literal: true

module Atlas
  module Tools
    class CallableTool
      def initialize(definition, registry)
        @definition = definition
        @registry = registry
      end

      def call(arguments:)
        @registry.dispatch(@definition.name, arguments: arguments)
      end
    end

    class Registry
      include Atlas::Ports::ToolRegistry

      THREAD_KEY = :atlas_tool_execution_context

      attr_reader :shell_approval, :policy_gate, :capability_context, :hook_runner, :guardrails

      def initialize(
        granted_capabilities: Capabilities::ALL,
        shell_approval: nil,
        write_approval: nil,
        policy_gate: nil,
        capability_context: nil,
        hook_runner: nil,
        guardrails: nil
      )
        @tools = {}
        @granted = granted_capabilities.to_set(&:to_s)
        @shell_approval = shell_approval || default_shell_approval
        @write_approval = write_approval || @shell_approval
        @policy_gate = policy_gate || PolicyGate.new
        @capability_context = capability_context || CapabilityContext.cli
        @hook_runner = hook_runner || NoopHookRunner.new
        @guardrails = guardrails || ParametricGuardrails.new
      end

      def granted_capabilities
        @granted
      end

      def register(name, definition)
        key = name.to_s
        @tools[key] = definition.is_a?(Definition) ? definition : Definition.build(name, &definition)
        self
      end

      def unregister(name)
        @tools.delete(name.to_s)
        self
      end

      def definition_for(name)
        @tools[name.to_s]
      end

      def fetch(name)
        definition = @tools[name.to_s]
        return nil unless definition

        CallableTool.new(definition, self)
      end

      def list
        @tools.keys.sort
      end

      def definitions
        @tools.values
      end

      def llm_tools
        @tools.values.map(&:llm_definition)
      end

      def dispatch(name, arguments: {})
        DispatchPipeline.new(
          tools: @tools,
          granted: @granted,
          policy_gate: @policy_gate,
          capability_context: @capability_context,
          shell_approval: @shell_approval,
          hook_runner: @hook_runner,
          guardrails: @guardrails,
          current_context: current_context
        ).call(name, arguments)
      end

      def with_capability_context(context)
        previous = @capability_context
        @capability_context = context
        yield
      ensure
        @capability_context = previous
      end

      def with_context(context)
        Thread.current[THREAD_KEY] = context
        yield
      ensure
        Thread.current[THREAD_KEY] = nil
      end

      def current_context
        Thread.current[THREAD_KEY] || default_execution_context
      end

      def default_execution_context
        security = SessionSecurity.build(
          surface: @capability_context.surface,
          cwd: Dir.pwd,
          base_path_policy: @guardrails.path_policy
        )
        ExecutionContext.new(
          cwd: Dir.pwd,
          shell_approval: @shell_approval,
          path_policy: security[:path_policy],
          allow_hosts: security[:allow_hosts].empty? ? @guardrails.allow_hosts : security[:allow_hosts],
          sandbox_runner: security[:sandbox_runner],
          security_profile: security[:security_profile],
          credential_broker: security[:credential_broker],
          network_env: security[:network_env],
          taint_tracker: security[:taint_tracker]
        )
      end

      private

      def default_shell_approval
        return ShellApproval::AutoApprove.new if ENV["ATLAS_ALLOW_HOST_SHELL"] == "1"
        return ShellApproval::AutoApprove.new if ENV["ATLAS_AUTO_APPROVE"] == "1"
        return ShellApproval::AutoApprove.new if Atlas::Runtime::ProviderFactory.dev_mock?
        return ShellApproval::AutoApprove.new if ENV["RACK_ENV"] == "test"

        ShellApproval::DenyAll.new
      end
    end
  end
end
