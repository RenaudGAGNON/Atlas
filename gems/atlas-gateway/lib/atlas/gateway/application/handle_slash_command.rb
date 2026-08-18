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
        run_turn: nil
      )
        @adapter = adapter
        @pairing_policy = pairing_policy
        @session_registry = session_registry
        @interrupt_turn = interrupt_turn
        @run_turn = run_turn
      end

      def call(user_id:, channel_id:, command:, options: {}, interaction_id: nil)
        unless @pairing_policy.authorized?(user_id: user_id)
          @adapter.reply(
            channel_id: channel_id,
            content: @pairing_policy.rejection_message(user_id: user_id)
          )
          return success(:rejected)
        end

        case command.to_s
        when "new"
          session_id = @session_registry.reset_session!(user_id: user_id)
          reply(channel_id, "New session: #{session_id}", interaction_id)
          success(session_id: session_id)
        when "model"
          model = options["model"] || options[:model]
          model = @session_registry.model_for(user_id: user_id) if model.nil? || model.to_s.empty?
          @session_registry.set_model!(user_id: user_id, model: model)
          reply(channel_id, "Model: #{model} (stub switch)", interaction_id)
          success(model: model)
        when "stop"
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
        when "usage"
          plan = Atlas::Context::BudgetSessionStore.last if defined?(Atlas::Context)
          text = if plan
                   JSON.pretty_generate(plan.to_h)
                 else
                   "No context budget plan recorded yet."
                 end
          reply(channel_id, text, interaction_id)
          success(:usage)
        else
          reply(channel_id, "Unknown command: /#{command}", interaction_id)
          failure(:unknown_command)
        end
      end

      private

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
