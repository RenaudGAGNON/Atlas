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
        def doctor
          Atlas::CLI::Doctor.run.each do |check|
            label = format("%-10s", check.name)
            puts "[#{check.status}] #{label} #{check.message}"
          end
        end

        desc "chat", "Interactive chat REPL"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def chat
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          Profile.ensure!(profile)

          tool_registry = Atlas::Tools::Boot.default_registry
          memory_store = Atlas::Memory::InMemoryStore.new
          provider = Atlas::Runtime::ProviderFactory.build
          summarizer = Atlas::Supervisor::MemoryContextWiring.slot_summarizer(llm_provider: provider)
          context_builder = Atlas::Context::BuildContext.new(
            recall_memory: lambda { |query:, limit:|
              memory_store.recall(query: query, scope: "project:repl", limit: limit)
            },
            summarizer: summarizer
          )
          interrupt_registry = Atlas::Runtime::InterruptTurn.new
          repl = nil
          unless Atlas::Runtime::ProviderFactory.openai_configured?
            provider.register("developer") do |messages|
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
          end

          run_turn = Atlas::Runtime::RunTurn.new(
            llm_provider: provider,
            tool_registry: tool_registry,
            context_builder: context_builder,
            interrupt_registry: interrupt_registry,
            on_turn_registered: ->(turn_id) { repl&.note_active_turn(turn_id) }
          )

          repl = ChatRepl.new(
            run_turn: run_turn,
            tool_registry: tool_registry,
            memory_store: memory_store,
            interrupt_registry: interrupt_registry,
            summarizer: summarizer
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
      end
    end
  end
end
