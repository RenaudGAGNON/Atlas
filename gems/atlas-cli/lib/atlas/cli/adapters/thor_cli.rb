# frozen_string_literal: true

require "thor"

module Atlas
  module CLI
    module Adapters
      class ThorCLI < Thor
        package_name "atlas"

        def self.exit_on_failure?
          true
        end

        map "-v" => :version
        map "--version" => :version

        desc "version", "Show Atlas version"
        def version
          yjit_status = if defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?
                          "enabled"
                        else
                          "disabled"
                        end
          git_sha = `git rev-parse --short HEAD 2>/dev/null`.strip
          git_sha = "unknown" if git_sha.empty?
          puts "atlas #{Atlas::VERSION} (ruby #{RUBY_VERSION}, yjit #{yjit_status}, git #{git_sha})"
        end

        desc "doctor", "Check local infrastructure"
        option :repair, type: :boolean, default: false, desc: "Propose or apply bounded repairs"
        option :dry_run, type: :boolean, default: true, desc: "With --repair, only print plan"
        option :json, type: :boolean, default: false
        def doctor
          Atlas::CLI::EnvFile.load!
          if options[:repair]
            result = Atlas::CLI::Doctor.repair(dry_run: options[:dry_run])
            if options[:json]
              require "json"
              puts JSON.pretty_generate(result)
            else
              mode = result[:dry_run] ? "dry-run" : "applied"
              puts "doctor repair #{mode}: #{result[:plan].size} actions"
              result[:plan].each { |a| puts "  - #{a[:id]}: #{a[:action]}" }
            end
            return
          end

          Atlas::CLI::Doctor.run.each do |check|
            label = format("%-10s", check.name)
            puts "[#{check.status}] #{label} #{check.message}"
          end
        end

        desc "setup", "Create .env, profile, and optional Docker/Discord wiring"
        option :solo, type: :boolean, default: false, desc: "Mock LLM + auto-approve (no API key)"
        option :docker, type: :boolean, default: false, desc: "docker compose up -d"
        option :optional, type: :boolean, default: false, desc: "Also start Qdrant + Neo4j"
        option :discord_channel, type: :string, desc: "Map a Discord channel snowflake to a team"
        option :team, type: :string, default: "dev", desc: "Team for --discord-channel"
        def setup
          result = Atlas::CLI::Setup.new.call(
            solo: options[:solo],
            docker: options[:docker],
            optional: options[:optional],
            discord_channel: options[:discord_channel],
            team: options[:team]
          )
          result.steps.each do |step|
            label = format("%-10s", step[:name])
            puts "[#{step[:status]}] #{label} #{step[:message]}"
          end
          puts
          puts "Next:"
          result.next_commands.each { |cmd| puts "  #{cmd}" }
          puts
          puts "Guide: docs/setup.md"
        end

        desc "chat", "Interactive chat REPL"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        option :team, type: :string, desc: "Team / service id"
        option :as, type: :string, desc: "Role to speak as"
        def chat
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          Profile.ensure!(profile)

          boot = Atlas::Boot.for(surface: :cli, config_root: Dir.pwd)
          team_registry = boot.team_registry
          org_registry = boot.org_registry
          service = org_registry.for_team(options[:team]) || org_registry.default_service
          role = options[:as] || service&.orchestrator_role || "developer"
          team_id = service&.team || options[:team]

          tool_registry = boot.registry
          role_tools = boot.role_tools
          active_registry = role.nil? ? tool_registry : role_tools.for_role(role)
          memory_store = Atlas::Memory::InMemoryStore.new
          provider = Atlas::Runtime::ProviderFactory.build
          summarizer = Atlas::Supervisor::MemoryContextWiring.slot_summarizer(llm_provider: provider)
          role_soul = ""
          if role
            role_profile = team_registry.role_profile(role)
            role_soul = Atlas::Team::SoulLoader.new.load(role_profile.value!) if role_profile.success?
          end
          context_builder = Atlas::Context::BuildContext.new(
            recall_memory: lambda { |query:, limit:|
              memory_store.recall(query: query, scope: "project:repl", limit: limit)
            },
            summarizer: summarizer,
            profile: profile,
            system_prompt: role_soul
          )
          interrupt_registry = Atlas::Runtime::InterruptTurn.new
          repl = nil

          event_store = begin
            db = Database.connect(profile: profile)
            db.table_exists?(:runtime_events) ? Atlas::Runtime::SequelEventStore.new(db) : nil
          rescue StandardError
            nil
          end

          if provider.respond_to?(:register) &&
             (Atlas::Runtime::ProviderFactory.dev_mock? || !Atlas::Runtime::ProviderFactory.llm_configured?)
            handler = lambda do |messages|
              if messages.any? { |m| m[:role] == :tool }
                { content: "Tool round complete.", tool_calls: [] }
              else
                {
                  content: "",
                  tool_calls: [
                    { id: "call_echo", name: "echo", arguments: '{"message":"hello from repl"}' }
                  ]
                }
              end
            end
            provider.register(role || "developer", &handler)
            provider.register("developer", &handler)
          end

          delegation_bus = Atlas::Supervisor::DelegationBus.new(
            llm_provider: provider,
            team_registry: team_registry,
            org_registry: org_registry
          )

          run_turn = Atlas::Runtime::RunTurn.new(
            llm_provider: provider,
            tool_registry: active_registry,
            context_builder: context_builder,
            interrupt_registry: interrupt_registry,
            hook_runner: boot.hook_runner,
            event_store: event_store,
            on_turn_registered: ->(turn_id) { repl&.note_active_turn(turn_id) }
          )

          repl = ChatRepl.new(
            run_turn: run_turn,
            tool_registry: active_registry,
            memory_store: memory_store,
            interrupt_registry: interrupt_registry,
            summarizer: summarizer,
            team_id: team_id,
            role: role,
            delegation_bus: delegation_bus
          )
          repl.run
        end

        desc "mission SUBCOMMAND", "Mission lifecycle commands"
        subcommand "mission", Commands::Mission

        desc "workflow SUBCOMMAND", "Workflow commands"
        subcommand "workflow", Commands::Workflow

        desc "gateway SUBCOMMAND", "Discord gateway commands"
        subcommand "gateway", Commands::Gateway

        desc "validate [PATHS]", "Validate tools and plugins"
        option :watch, type: :boolean, default: false, desc: "Watch files and re-run validation"
        option :interval, type: :numeric, default: 1.0, desc: "Watch poll interval in seconds"
        def validate(*paths)
          code = Commands::Validate.run(
            paths: paths,
            watch: options[:watch],
            interval: options[:interval]
          )
          exit(code) unless code.zero?
        end

        desc "plugins SUBCOMMAND", "Plugin management"
        subcommand "plugins", Commands::Plugins

        desc "mcp SUBCOMMAND", "MCP server tools"
        subcommand "mcp", Commands::Mcp

        desc "export SUBCOMMAND", "Export datasets (trajectories, Atropos)"
        subcommand "export", Commands::Export

        desc "graph SUBCOMMAND", "Decision graph (Neo4j sync/query/viz)"
        subcommand "graph", Commands::Graph

        desc "admin SUBCOMMAND", "Loopback operator UI"
        subcommand "admin", Commands::Admin

        desc "swarm SUBCOMMAND", "Local Swarm lite (no fleet discovery)"
        subcommand "swarm", Commands::Swarm

        desc "replay SUBCOMMAND", "Replay runtime event logs"
        subcommand "replay", Commands::Replay

        desc "trace SUBCOMMAND", "Inspect runtime traces"
        subcommand "trace", Commands::Trace

        desc "session SUBCOMMAND", "Session log (trajectory)"
        subcommand "session", Commands::Session

        desc "improve SUBCOMMAND", "Improvement loop (metrics, proposals, apply)"
        subcommand "improve", Commands::Improve

        desc "rex SUBCOMMAND", "Weekly REX report → PR"
        subcommand "rex", Commands::Rex

        desc "approve SUBCOMMAND", "Manage durable approval requests"
        subcommand "approve", Commands::Approve

        desc "credentials SUBCOMMAND", "Credential broker (scopes / mint)"
        subcommand "credentials", Commands::Credentials

        desc "memory SUBCOMMAND", "Memory stats / prune / recall"
        subcommand "memory", Commands::Memory

        desc "skill SUBCOMMAND", "Skills workshop (stage / promote / cards)"
        subcommand "skill", Commands::Skill

        desc "tool SUBCOMMAND", "Reusable Ruby tool packs + sandbox doctor"
        subcommand "tool", Commands::Tool

        desc "secrets SUBCOMMAND", "SecretRef placeholders / mint"
        subcommand "secrets", Commands::Secrets

        desc "update SUBCOMMAND", "Update / install health checks"
        subcommand "update", Commands::Update

        desc "agent SUBCOMMAND", "Inspect agents and security profiles"
        subcommand "agent", Commands::Agent

        desc "egress SUBCOMMAND", "Network egress profiles / local proxy"
        subcommand "egress", Commands::Egress

        desc "cron SUBCOMMAND", "Schedule tasks and workflow cron"
        subcommand "cron", Commands::Cron
      end
    end
  end
end
