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
        memory_store: nil,
        interrupt_registry: nil,
        summarizer: nil,
        team_id: nil,
        role: "developer",
        delegation_bus: nil
      )
        @run_turn = run_turn
        @tool_registry = tool_registry
        @renderer = renderer
        @model = model
        @model_pinned = false
        @session_id = SecureRandom.uuid
        @memory_store = memory_store
        @interrupt_registry = interrupt_registry
        @summarizer = summarizer
        @active_turn_id = nil
        @team_id = team_id
        @role = role
        @delegation_bus = delegation_bus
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

      def note_active_turn(turn_id)
        @active_turn_id = turn_id
      end

      def handle_input(line)
        stripped = line.strip
        return if stripped.empty?

        if stripped.start_with?("/")
          handle_slash(stripped)
          return
        end

        @tool_registry.with_context(
          Atlas::Tools::ExecutionContext.new(
            memory_store: @memory_store,
            session_id: @session_id,
            team_id: @team_id,
            role: @role,
            delegation_bus: @delegation_bus
          )
        ) do
          turn_model = resolve_turn_model(stripped)
          result = @run_turn.call(
            session_id: @session_id,
            user_message: stripped,
            tools: @tool_registry.llm_tools,
            system_role: @role || "developer",
            team: @team_id,
            model: turn_model
          )

          if result.success?
            payload = result.value!
            puts payload[:assistant_message]
          else
            puts "Error: #{result.failure}"
          end
        end
      end

      private

      def resolve_turn_model(message)
        return @model if @model_pinned

        router = begin
          require "atlas/router"
          Atlas::Router::DecisionFactory.build_resolve_model(config_root: Dir.pwd)
        rescue StandardError
          nil
        end
        return @model unless router

        task = { objective: message.to_s }
        # Omit task_role so the decision classifier can pick role/type when useful.
        result = router.call(task: task)
        result.success? ? result.value!.model : @model
      rescue StandardError
        @model
      end

      def handle_slash(command)
        parts = command.split(/\s+/, 2)
        name = parts[0]
        arg = parts[1]

        case name
        when "/help"
          puts "Slash: /new /model [name] /stop /usage /compress /team"
        when "/new"
          @session_id = SecureRandom.uuid
          puts "New session: #{@session_id}"
        when "/model"
          require "atlas/router"
          if arg.to_s.strip.empty?
            router = Atlas::Router::DecisionFactory.build_resolve_model(config_root: Dir.pwd) ||
                     Atlas::Router::ResolveModel.new
            spec = router.call(task: { task_role: "developer" })
            @model = spec.success? ? spec.value!.model : @model
            @model_pinned = false
          else
            @model = arg
            @model_pinned = true
          end
          puts "Model: #{@model}#{@model_pinned ? ' (pinned)' : ''}"
        when "/stop"
          interrupt_active_turn
        when "/usage"
          plan = Atlas::Context::BudgetSessionStore.last if defined?(Atlas::Context)
          if plan
            puts JSON.generate(plan.to_h)
          else
            puts "No context budget plan recorded yet."
          end
        when "/compress"
          compress_last_plan
        else
          puts "Unknown command: #{name}"
        end
      end

      def interrupt_active_turn
        unless @interrupt_registry && @active_turn_id
          puts "No active turn to interrupt."
          return
        end

        result = @interrupt_registry.call(turn_id: @active_turn_id)
        if result.success?
          puts "Interrupted turn #{@active_turn_id}"
        else
          puts "No active turn to interrupt."
        end
      end

      def compress_last_plan
        unless defined?(Atlas::Context)
          puts "Context budget is unavailable."
          return
        end

        plan = Atlas::Context::BudgetSessionStore.last
        unless plan
          puts "No context budget plan to compress — send a message first."
          return
        end

        result = Atlas::Context::CompressPlan.new(summarizer: @summarizer).call(plan)
        if result.success?
          compressed = result.value!
          Atlas::Context::BudgetSessionStore.record(compressed)
          puts JSON.generate(compressed.to_h)
        else
          puts "Compress failed: #{result.failure}"
        end
      end
    end
  end
end

require "securerandom"
