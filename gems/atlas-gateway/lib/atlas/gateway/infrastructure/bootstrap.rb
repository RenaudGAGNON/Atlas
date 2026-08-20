# frozen_string_literal: true

module Atlas
  module Gateway
    module Bootstrap
      module_function

      def build(config_root: Dir.pwd, worker_script: nil, adapter: nil)
        config = ConfigLoader.new(config_root: config_root).load
        pairing = PairingPolicy.new(
          allowed_users: config.allowed_users,
          pairing_enabled: config.pairing_enabled,
          pairing_code: config.pairing_code
        )
        sessions = SessionRegistry.new
        interrupt_turn = Atlas::Runtime::InterruptTurn.new

        tool_registry = Atlas::Tools::Boot.default_registry
        memory_store = Atlas::Memory::InMemoryStore.new
        context_builder = Atlas::Context::BuildContext.new(
          recall_memory: lambda { |query:, limit:|
            memory_store.recall(query: query, scope: "project:discord", limit: limit)
          }
        )
        provider = Atlas::Runtime::ProviderFactory.build
        unless Atlas::Runtime::ProviderFactory.openai_configured?
          provider.register("developer") do |messages|
            if messages.any? { |m| m[:role] == :tool }
              { content: "Tool round complete.", tool_calls: [] }
            else
              { content: "Atlas gateway reply.", tool_calls: [] }
            end
          end
        end

        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: provider,
          tool_registry: tool_registry,
          context_builder: context_builder,
          interrupt_registry: interrupt_turn,
          on_turn_registered: lambda { |turn_id|
            # user_id is bound per HandleMessage call via thread-local in gateway wiring
            user_id = Thread.current[:atlas_gateway_user_id]
            sessions.track_turn!(user_id: user_id, turn_id: turn_id) if user_id
          }
        )

        discord_adapter = adapter || DiscordAdapter.new(
          config: config,
          config_root: config_root,
          worker_script: worker_script
        )

        handle_message = HandleMessage.new(
          adapter: discord_adapter,
          pairing_policy: pairing,
          session_registry: sessions,
          run_turn: TrackingRunTurn.new(run_turn: run_turn),
          tool_registry: tool_registry,
          memory_store: memory_store
        )

        handle_slash = HandleSlashCommand.new(
          adapter: discord_adapter,
          pairing_policy: pairing,
          session_registry: sessions,
          interrupt_turn: interrupt_turn,
          run_turn: run_turn
        )

        handle_mission = HandleMissionNotify.new(adapter: discord_adapter)

        start_gateway = StartGateway.new(
          adapter: discord_adapter,
          handle_message: handle_message,
          handle_slash_command: handle_slash,
          handle_mission_notify: handle_mission,
          slash_registrar: SlashCommandRegistrar.new
        )

        {
          config: config,
          adapter: discord_adapter,
          start_gateway: start_gateway,
          pairing_policy: pairing,
          session_registry: sessions,
          interrupt_turn: interrupt_turn,
          handle_message: handle_message,
          handle_slash_command: handle_slash
        }
      end

      class TrackingRunTurn
        def initialize(run_turn:)
          @run_turn = run_turn
        end

        def call(user_id:, **)
          Thread.current[:atlas_gateway_user_id] = user_id
          @run_turn.call(**)
        ensure
          Thread.current[:atlas_gateway_user_id] = nil
        end
      end
    end
  end
end
