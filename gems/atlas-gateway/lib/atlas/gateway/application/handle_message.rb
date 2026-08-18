# frozen_string_literal: true

module Atlas
  module Gateway
    class HandleMessage
      include Atlas::Types::ResultMixin

      def initialize(
        adapter:,
        pairing_policy:,
        session_registry:,
        run_turn:,
        tool_registry:,
        renderer: DiscordRenderer.new,
        memory_store: nil
      )
        @adapter = adapter
        @pairing_policy = pairing_policy
        @session_registry = session_registry
        @run_turn = run_turn
        @tool_registry = tool_registry
        @renderer = renderer
        @memory_store = memory_store
      end

      def call(user_id:, channel_id:, content:, message_id: nil)
        unless @pairing_policy.authorized?(user_id: user_id)
          @adapter.reply(
            channel_id: channel_id,
            content: @pairing_policy.rejection_message(user_id: user_id),
            reference_message_id: message_id
          )
          return success(:rejected)
        end

        session_id = @session_registry.session_id_for(user_id: user_id)
        progress_id = nil

        @tool_registry.with_context(
          Atlas::Tools::ExecutionContext.new(memory_store: @memory_store)
        ) do
          progress_id = send_progress(channel_id, "Thinking…")

          result = @run_turn.call(
            user_id: user_id,
            session_id: session_id,
            user_message: content,
            tools: @tool_registry.llm_tools,
            system_role: "developer"
          )

          if result.success?
            payload = result.value!
            @session_registry.track_turn!(user_id: user_id, turn_id: payload[:turn_id])
            @session_registry.clear_turn!(user_id: user_id)
            text = payload[:assistant_message].to_s
            deliver_reply(channel_id, message_id, progress_id, text)
            success(payload)
          else
            deliver_reply(channel_id, message_id, progress_id, "Error: #{result.failure}")
            failure(result.failure)
          end
        end
      rescue StandardError => e
        deliver_reply(channel_id, message_id, progress_id, "Error: #{e.message}")
        failure(e)
      end

      private

      def send_progress(channel_id, status)
        content = @renderer.render_progress(status: status)
        @adapter.send_message(channel_id: channel_id, content: content)
      end

      def deliver_reply(channel_id, message_id, progress_id, text)
        if progress_id
          @adapter.edit_message(channel_id: channel_id, message_id: progress_id, content: text)
        else
          @adapter.reply(
            channel_id: channel_id,
            content: text,
            reference_message_id: message_id
          )
        end
      end
    end
  end
end
