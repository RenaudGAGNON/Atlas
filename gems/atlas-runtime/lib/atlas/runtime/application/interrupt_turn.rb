# frozen_string_literal: true

module Atlas
  module Runtime
    class InterruptTurn
      include Atlas::Types::ResultMixin

      def initialize(active_turns: {})
        @active_turns = active_turns
      end

      def call(turn_id:, llm_provider: nil)
        entry = @active_turns[turn_id]
        return failure(Atlas::Types::NotFoundError.new("turn not active: #{turn_id}")) unless entry

        turn = entry[:turn]
        provider = llm_provider || entry[:llm_provider]
        fiber = entry[:fiber]

        cancel_provider(provider, turn)

        same_thread = entry[:thread].nil? || entry[:thread] == Thread.current
        if same_thread && fiber&.alive? && fiber != Fiber.current
          raise_in_fiber(fiber)
        elsif same_thread && turn.state_machine.calling_llm? && turn.state_machine.can_transition?(:interrupted)
          turn.state_machine.transition!(:interrupted)
        end

        @active_turns.delete(turn_id)
        success(turn)
      rescue StandardError => e
        failure(e)
      end

      def register(turn_id, turn:, llm_provider: nil, fiber: nil, thread: nil)
        @active_turns[turn_id] = {
          turn: turn,
          llm_provider: llm_provider,
          fiber: fiber,
          thread: thread || Thread.current
        }
      end

      def unregister(turn_id)
        @active_turns.delete(turn_id)
      end

      private

      def cancel_provider(provider, turn)
        return unless provider.respond_to?(:cancel)

        provider.cancel(request_id: turn.request_id)
      end

      def raise_in_fiber(fiber)
        fiber.raise(InterruptTurnError, "turn interrupted")
      rescue FiberError
        nil
      end
    end

    class InterruptTurnError < Atlas::Error; end
  end
end
