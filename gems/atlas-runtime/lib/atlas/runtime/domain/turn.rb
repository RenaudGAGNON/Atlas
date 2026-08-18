# frozen_string_literal: true

require "securerandom"

module Atlas
  module Runtime
    class Turn
      attr_reader :id, :session_id, :user_message, :assistant_message, :tool_rounds, :state_machine

      def initialize(session_id:, user_message:, id: SecureRandom.uuid, state_machine: nil)
        @id = id
        @session_id = session_id
        @user_message = user_message
        @assistant_message = nil
        @tool_rounds = 0
        @state_machine = state_machine || StateMachine.new
        @request_id = nil
      end

      attr_accessor :request_id

      def complete!(assistant_message:)
        @assistant_message = assistant_message
      end

      def increment_tool_round!
        @tool_rounds += 1
      end

      def state
        @state_machine.state
      end
    end
  end
end
