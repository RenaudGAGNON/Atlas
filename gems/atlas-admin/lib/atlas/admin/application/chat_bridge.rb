# frozen_string_literal: true

require "json"
require "securerandom"
require "atlas/gateway"
require "atlas/supervisor"
require "atlas/runtime"
require "atlas/memory"
require "atlas/context"

module Atlas
  module Admin
    class ChatBridge
      attr_reader :adapter, :session_registry, :handle_message, :conversation_store

      def initialize(config_root: Dir.pwd, event_store: nil, db: nil)
        @config_root = config_root
        @adapter = Atlas::Gateway::WebChannelAdapter.new
        @adapter.start
        @session_registry = Atlas::Gateway::SessionRegistry.new
        @pairing = Atlas::Gateway::PairingPolicy.new(
          allowed_users: ["web-operator"],
          pairing_enabled: false
        )
        @db = db || Atlas::Gateway::Bootstrap.default_db
        @conversation_store = Atlas::Gateway::SequelConversationStore.new(@db)
        shell_approval = build_shell_approval(@db)
        boot = Atlas::Boot.for(
          surface: :admin,
          config_root: config_root,
          load_mcp: false,
          shell_approval: shell_approval
        )
        memory_store = begin
          Atlas::Memory::SequelMemoryStore.new(@db)
        rescue StandardError
          Atlas::Memory::InMemoryStore.new
        end
        context_builder = Atlas::Context::BuildContext.new(
          system_prompt: lambda { |_kwargs = nil|
            Thread.current[:atlas_agent_soul].to_s
          },
          recall_memory: lambda { |query:, limit:|
            scope = Thread.current[:atlas_agent_memory_scope] || "project:web"
            memory_store.recall(query: query, scope: scope, limit: limit)
          }
        )
        provider = Atlas::Runtime::ProviderFactory.build
        if provider.is_a?(Atlas::Runtime::MockProvider)
          provider.register("developer") do |_messages|
            { content: "Atlas operator chat reply.", tool_calls: [] }
          end
        end
        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: provider,
          tool_registry: boot.registry,
          context_builder: context_builder,
          hook_runner: boot.hook_runner,
          event_store: event_store
        )
        tracking = Atlas::Gateway::Bootstrap::TrackingRunTurn.new(run_turn: run_turn)
        org_resolver = Atlas::Gateway::OrgSessionResolver.new(
          org_registry: boot.org_registry,
          session_registry: @session_registry,
          agent_registry: boot.agent_registry,
          surface: :web
        )
        @handle_message = Atlas::Gateway::HandleMessage.new(
          adapter: @adapter,
          pairing_policy: @pairing,
          session_registry: @session_registry,
          run_turn: tracking,
          tool_registry: boot.registry,
          memory_store: memory_store,
          org_resolver: org_resolver,
          team_registry: boot.team_registry,
          agent_registry: boot.agent_registry,
          role_tools: boot.role_tools,
          conversation_store: @conversation_store,
          surface: :web,
          config_root: config_root
        )
        @memory_store = memory_store
        @boot = boot
      end

      def post_message(content:, user_id: "web-operator", channel_id: "web-default", thread_id: nil)
        message_id = @adapter.enqueue_user_message(
          user_id: user_id,
          channel_id: channel_id,
          content: content,
          thread_id: thread_id
        )
        Thread.new do
          @handle_message.call(
            user_id: user_id,
            channel_id: channel_id,
            content: content,
            message_id: message_id,
            thread_id: thread_id
          )
        rescue StandardError => e
          warn "[atlas-admin] chat turn failed: #{e.class}: #{e.message}"
        end
        thread = if thread_id
                   @conversation_store.get_thread(thread_id)
                 else
                   @conversation_store.list_threads(surface: "web", user_id: user_id, channel_id: channel_id).first
                 end
        {
          message_id: message_id,
          channel_id: channel_id,
          thread_id: thread&.dig(:id),
          session_id: thread&.dig(:session_id) || @session_registry.session_id_for(user_id: user_id)
        }
      end

      def messages(channel_id:)
        thread = @conversation_store.list_threads(surface: "web", channel_id: channel_id).first
        return @adapter.messages_for(channel_id) unless thread

        @conversation_store.list_messages(thread[:id]).map do |m|
          { id: m[:id], role: m[:role], content: m[:content], at: m[:created_at] }
        end
      end

      def session_id_for(user_id: "web-operator")
        @session_registry.session_id_for(user_id: user_id)
      end

      def compress_thread(thread_id)
        Atlas::Gateway::ThreadCompressor.new(
          store: @conversation_store,
          memory_store: @memory_store
        ).call(thread_id: thread_id)
      end

      private

      def build_shell_approval(db)
        return Atlas::Tools::ShellApproval::AutoApprove.new if ENV["ATLAS_AUTO_APPROVE"] == "1"

        human = Atlas::Supervisor::DurableHumanApproval.new(db)
        Atlas::Tools::ShellApproval::Durable.new(human)
      rescue StandardError => e
        warn "[atlas-admin] durable approval unavailable (#{e.class}: #{e.message}) — shell stays deny-by-default"
        Atlas::Tools::ShellApproval::DenyAll.new
      end
    end
  end
end
