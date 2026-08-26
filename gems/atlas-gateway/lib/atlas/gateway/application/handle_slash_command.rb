# frozen_string_literal: true

require "json"

module Atlas
  module Gateway
    class HandleSlashCommand
      include Atlas::Types::ResultMixin

      def initialize(
        adapter:,
        pairing_policy:,
        session_registry:,
        interrupt_turn:,
        run_turn: nil,
        conversation_store: nil,
        memory_store: nil
      )
        @adapter = adapter
        @pairing_policy = pairing_policy
        @session_registry = session_registry
        @interrupt_turn = interrupt_turn
        @run_turn = run_turn
        @conversation_store = conversation_store
        @memory_store = memory_store
      end

      def call(user_id:, channel_id:, command:, options: {}, interaction_id: nil)
        unless @pairing_policy.authorized?(user_id: user_id, channel_id: channel_id, surface: :gateway)
          @adapter.reply(
            channel_id: channel_id,
            content: @pairing_policy.rejection_message(user_id: user_id)
          )
          return success(:rejected)
        end

        case command.to_s
        when "new"
          new_thread(user_id, channel_id, interaction_id)
        when "model"
          model = options["model"] || options[:model]
          model = @session_registry.model_for(user_id: user_id) if model.nil? || model.to_s.empty?
          @session_registry.set_model!(user_id: user_id, model: model)
          reply(channel_id, "Model: #{model}", interaction_id)
          success(model: model)
        when "stop"
          stop_turn(user_id, channel_id, interaction_id)
        when "team"
          bind_team(user_id, channel_id, options, interaction_id)
        when "usage"
          plan = Atlas::Context::BudgetSessionStore.last if defined?(Atlas::Context)
          text = if plan
                   JSON.pretty_generate(plan.to_h)
                 else
                   "No context budget plan recorded yet."
                 end
          reply(channel_id, text, interaction_id)
          success(:usage)
        when "compress"
          compress_thread(user_id, channel_id, interaction_id)
        else
          reply(channel_id, "Unknown command: /#{command}", interaction_id)
          failure(:unknown_command)
        end
      end

      private

      def new_thread(user_id, channel_id, interaction_id)
        if @conversation_store
          active = @conversation_store.list_threads(surface: "discord", user_id: user_id, channel_id: channel_id).first
          @conversation_store.archive_thread!(active[:id]) if active
          thread = @conversation_store.find_or_create_thread!(
            surface: "discord",
            user_id: user_id,
            channel_id: channel_id,
            session_id: @session_registry.reset_session!(user_id: user_id)
          )
          reply(channel_id, "New thread: #{thread[:id]}", interaction_id)
          success(thread_id: thread[:id], session_id: thread[:session_id])
        else
          session_id = @session_registry.reset_session!(user_id: user_id)
          reply(channel_id, "New session: #{session_id}", interaction_id)
          success(session_id: session_id)
        end
      end

      def compress_thread(user_id, channel_id, interaction_id)
        unless @conversation_store
          reply(channel_id, "Conversation store unavailable.", interaction_id)
          return failure(:no_store)
        end

        thread = @conversation_store.list_threads(surface: "discord", user_id: user_id, channel_id: channel_id).first
        unless thread
          reply(channel_id, "No active thread to compress.", interaction_id)
          return success(:noop)
        end

        result = ThreadCompressor.new(
          store: @conversation_store,
          memory_store: @memory_store
        ).call(thread_id: thread[:id])
        if result.success?
          reply(channel_id, "Compressed thread. Summary attached.", interaction_id)
          success(result.value!)
        else
          reply(channel_id, "Compress failed: #{result.failure}", interaction_id)
          failure(result.failure)
        end
      end

      def stop_turn(user_id, channel_id, interaction_id)
        turn_id = @session_registry.active_turn_id(user_id: user_id)
        if turn_id
          result = @interrupt_turn.call(turn_id: turn_id)
          if result.success?
            @session_registry.clear_turn!(user_id: user_id)
            reply(channel_id, "Turn interrupted.", interaction_id)
            success(:interrupted)
          else
            reply(channel_id, "Could not interrupt turn.", interaction_id)
            failure(result.failure)
          end
        else
          reply(channel_id, "No active turn to interrupt.", interaction_id)
          success(:noop)
        end
      end

      def bind_team(user_id, channel_id, options, interaction_id)
        team = options["team"] || options[:team]
        org = Atlas::Team::OrgRegistry.new
        service = org.for_team(team)
        if service.nil?
          found = org.find(team)
          if found.failure?
            reply(channel_id, "Unknown team: #{team}", interaction_id)
            return failure(found.failure)
          end
          service = found.value!
        end

        @session_registry.set_owner!(
          user_id: user_id,
          team: service.team,
          role: service.orchestrator_role
        )
        reply(channel_id, "Team: #{service.team} (#{service.orchestrator_role})", interaction_id)
        success(team: service.team)
      end

      def reply(channel_id, content, interaction_id)
        @adapter.reply(
          channel_id: channel_id,
          content: content,
          reference_message_id: interaction_id
        )
      end
    end
  end
end
