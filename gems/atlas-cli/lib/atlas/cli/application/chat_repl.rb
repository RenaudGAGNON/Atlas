# frozen_string_literal: true

require "json"

module Atlas
  module CLI
    class ChatRepl
      def initialize(
        run_turn:,
        tool_registry:,
        renderer: Atlas::Response::CLIRenderer.new,
        model: "gpt-4o-mini",
        memory_store: nil
      )
        @run_turn = run_turn
        @tool_registry = tool_registry
        @renderer = renderer
        @model = model
        @session_id = SecureRandom.uuid
        @memory_store = memory_store
      end

      def run
        require "reline"
        puts "Atlas chat (session #{@session_id}). Type /help for commands."
        loop do
          line = Reline.readline("atlas> ", true)
          break if line.nil? || line.strip == "exit"

          handle_input(line)
        end
      end

      private

      def handle_input(line)
        stripped = line.strip
        return if stripped.empty?

        if stripped.start_with?("/")
          handle_slash(stripped)
          return
        end

        @tool_registry.with_context(
          Atlas::Tools::ExecutionContext.new(memory_store: @memory_store)
        ) do
          result = @run_turn.call(
            session_id: @session_id,
            user_message: stripped,
            tools: @tool_registry.llm_tools,
            system_role: "developer"
          )

          if result.success?
            payload = result.value!
            puts payload[:assistant_message]
          else
            puts "Error: #{result.failure}"
          end
        end
      end

      def handle_slash(command)
        parts = command.split(/\s+/, 2)
        name = parts[0]
        arg = parts[1]

        case name
        when "/help"
          puts "Slash: /new /model [name] /stop /usage /compress"
        when "/new"
          @session_id = SecureRandom.uuid
          puts "New session: #{@session_id}"
        when "/model"
          require "atlas/router"
          config_path = File.expand_path("../../../../../../config/router.yml", __dir__)
          router = Atlas::Router::ResolveModel.new(config_path: config_path)
          spec = router.call(task: { task_role: "developer" })
          resolved = spec.success? ? spec.value!.model : @model
          @model = arg || resolved
          puts "Model: #{@model}"
        when "/stop"
          puts "Interrupt stub (no active turn fiber)"
        when "/usage"
          plan = Atlas::Context::BudgetSessionStore.last if defined?(Atlas::Context)
          if plan
            puts JSON.generate(plan.to_h)
          else
            puts "No context budget plan recorded yet."
          end
        when "/compress"
          puts "Compress stub — logged only"
        else
          puts "Unknown command: #{name}"
        end
      end
    end
  end
end

require "securerandom"
