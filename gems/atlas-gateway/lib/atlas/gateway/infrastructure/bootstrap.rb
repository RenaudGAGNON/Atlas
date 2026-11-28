# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Atlas
  module Gateway
    module Bootstrap
      module_function

      def build(config_root: Dir.pwd, worker_script: nil, adapter: nil, db: nil)
        config = ConfigLoader.new(config_root: config_root).load
        pairing = PairingPolicy.new(
          allowed_users: config.allowed_users,
          pairing_enabled: config.pairing_enabled,
          pairing_code: config.pairing_code
        )
        sessions = SessionRegistry.new
        interrupt_turn = Atlas::Runtime::InterruptTurn.new
        db ||= default_db
        conversation_store = SequelConversationStore.new(db)

        boot = Atlas::Boot.for(surface: :gateway, config_root: config_root)
        tool_registry = boot.registry
        role_tools = boot.role_tools
        team_registry = boot.team_registry
        org_registry = boot.org_registry
        agent_registry = boot.agent_registry
        org_resolver = OrgSessionResolver.new(
          org_registry: org_registry,
          session_registry: sessions,
          agent_registry: agent_registry,
          surface: :discord
        )

        memory_store = Atlas::Memory::InMemoryStore.new
        context_builder = Atlas::Context::BuildContext.new(
          system_prompt: lambda { |_kwargs = nil|
            Thread.current[:atlas_agent_soul].to_s
          },
          recall_memory: lambda { |query:, limit:|
            scope = Thread.current[:atlas_agent_memory_scope] || "project:discord"
            memory_store.recall(query: query, scope: scope, limit: limit)
          }
        )
        provider = Atlas::Runtime::ProviderFactory.build
        if provider.is_a?(Atlas::Runtime::MockProvider)
          provider.register("developer") do |messages|
            if messages.any? { |m| m[:role] == :tool }
              { content: "Tool round complete.", tool_calls: [] }
            else
              { content: "Atlas gateway reply.", tool_calls: [] }
            end
          end
        end

        delegation_bus = Atlas::Supervisor::DelegationBus.new(
          llm_provider: provider,
          team_registry: team_registry,
          org_registry: org_registry
        )

        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: provider,
          tool_registry: tool_registry,
          context_builder: context_builder,
          interrupt_registry: interrupt_turn,
          hook_runner: boot.hook_runner,
          event_store: begin
            db.table_exists?(:runtime_events) ? Atlas::Runtime::SequelEventStore.new(db) : nil
          rescue StandardError
            nil
          end,
          on_turn_registered: lambda { |turn_id|
            user_id = Thread.current[:atlas_gateway_user_id]
            sessions.track_turn!(user_id: user_id, turn_id: turn_id) if user_id
          }
        )

        discord_adapter = adapter || DiscordAdapter.new(
          config: config,
          config_root: config_root,
          worker_script: worker_script
        )

        stt = SttFactory.build(config)
        inbound_audio = if stt
                          ResolveInboundAudio.new(
                            stt: stt,
                            max_bytes: config.stt.max_bytes,
                            max_attachments: config.stt.max_attachments
                          )
                        end

        vision = VisionFactory.build(config)
        inbound_image = if vision
                          ResolveInboundImage.new(
                            vision: vision,
                            max_bytes: config.vision.max_bytes,
                            max_attachments: config.vision.max_attachments,
                            prompt: config.vision.prompt
                          )
                        end

        turn_gate = begin
          require "atlas/router"
          Atlas::Router::DecisionFactory.build_turn_gate(config_root: config_root)
        rescue StandardError => e
          warn "[atlas-gateway] decision turn gate unavailable: #{e.message}"
          nil
        end

        handle_message = HandleMessage.new(
          adapter: discord_adapter,
          pairing_policy: pairing,
          session_registry: sessions,
          run_turn: TrackingRunTurn.new(run_turn: run_turn),
          tool_registry: tool_registry,
          memory_store: memory_store,
          org_resolver: org_resolver,
          team_registry: team_registry,
          agent_registry: agent_registry,
          role_tools: role_tools,
          delegation_bus: delegation_bus,
          conversation_store: conversation_store,
          surface: :discord,
          config_root: config_root,
          turn_gate: turn_gate
        )

        handle_slash = HandleSlashCommand.new(
          adapter: discord_adapter,
          pairing_policy: pairing,
          session_registry: sessions,
          interrupt_turn: interrupt_turn,
          run_turn: run_turn,
          conversation_store: conversation_store,
          memory_store: memory_store
        )

        handle_mission = HandleMissionNotify.new(adapter: discord_adapter)

        start_gateway = StartGateway.new(
          adapter: discord_adapter,
          handle_message: handle_message,
          handle_slash_command: handle_slash,
          handle_mission_notify: handle_mission,
          slash_registrar: SlashCommandRegistrar.new,
          inbound_audio: inbound_audio,
          inbound_image: inbound_image
        )

        {
          config: config,
          adapter: discord_adapter,
          start_gateway: start_gateway,
          pairing_policy: pairing,
          session_registry: sessions,
          interrupt_turn: interrupt_turn,
          handle_message: handle_message,
          handle_slash_command: handle_slash,
          conversation_store: conversation_store,
          inbound_audio: inbound_audio,
          inbound_image: inbound_image,
          db: db,
          boot: boot
        }
      end

      def default_db
        require "sequel"
        db = if (url = ENV.fetch("DATABASE_URL", nil)) && !url.to_s.strip.empty?
               Sequel.connect(url)
             else
               profile = ENV.fetch("ATLAS_PROFILE", "default")
               path = File.expand_path("~/.atlas/profiles/#{profile}/atlas.db")
               FileUtils.mkdir_p(File.dirname(path))
               Sequel.sqlite(path)
             end
        Atlas::Runtime::SequelSupport.enable_postgres_json!(db)
        db
      rescue StandardError
        require "sequel"
        Sequel.sqlite(File.join(Dir.tmpdir, "atlas-gateway-#{Process.pid}.db"))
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
