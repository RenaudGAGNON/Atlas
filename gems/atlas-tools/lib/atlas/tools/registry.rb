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

      def initialize(
        granted_capabilities: Capabilities::ALL,
        shell_approval: ShellApproval::AutoApprove.new,
        write_approval: nil
      )
        @tools = {}
        @granted = granted_capabilities.to_set(&:to_s)
        @shell_approval = shell_approval
        @write_approval = write_approval || shell_approval
      end

      def register(name, definition)
        key = name.to_s
        @tools[key] = definition.is_a?(Definition) ? definition : Definition.build(name, &definition)
        self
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
        definition = @tools[name.to_s]
        return Atlas::Response.denied("unknown tool: #{name}") unless definition

        missing = definition.capabilities - @granted.to_a
        if missing.any?
          return Atlas::Response.build do |r|
            r.text "Missing capabilities: #{missing.join(', ')}"
            r.code Atlas::Response::Codes::TOOL_DENIED, details: { missing: missing }
          end
        end

        validation = definition.schema.call(normalize_arguments(arguments))
        unless validation.success?
          return Atlas::Response.validation_failed(
            "Invalid arguments",
            details: validation.errors.to_h
          )
        end

        base = current_context
        ctx = ExecutionContext.new(
          cwd: base.cwd,
          memory_store: base.memory_store,
          todos: base.todos,
          shell_approval: @shell_approval
        )
        kwargs = validation.to_h
        kwargs[:ctx] = ctx
        definition.executor.call(**kwargs)
      rescue StandardError => e
        Atlas::Response.build do |r|
          r.text e.message
          r.code Atlas::Response::Codes::PARTIAL, details: { error_class: e.class.name }
        end
      end

      def with_context(context)
        Thread.current[THREAD_KEY] = context
        yield
      ensure
        Thread.current[THREAD_KEY] = nil
      end

      def current_context
        Thread.current[THREAD_KEY] || ExecutionContext.new
      end

      private

      def normalize_arguments(arguments)
        return arguments if arguments.is_a?(Hash)

        {}
      end
    end
  end
end
