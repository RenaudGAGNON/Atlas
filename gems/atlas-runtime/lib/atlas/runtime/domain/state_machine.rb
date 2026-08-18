# frozen_string_literal: true

module Atlas
  module Runtime
    class IllegalTransitionError < Atlas::Error
      attr_reader :state, :event

      def initialize(state, event)
        @state = state
        @event = event
        super("illegal transition: #{state} + #{event}")
      end
    end

    class StateMachine
      STATES = %i[idle assembling calling_llm parsing executing_tools persisting].freeze

      TRANSITIONS = {
        idle: { begin_turn: :assembling },
        assembling: { context_assembled: :calling_llm },
        calling_llm: { stream_complete: :parsing, interrupted: :idle },
        parsing: { tool_calls_parsed: :executing_tools, response_ready: :persisting },
        executing_tools: { tools_executed: :calling_llm, tools_failed: :persisting },
        persisting: { turn_persisted: :idle }
      }.freeze

      attr_reader :state, :history

      def initialize(state: :idle)
        @state = state
        @history = []
      end

      def idle? = @state == :idle
      def assembling? = @state == :assembling
      def calling_llm? = @state == :calling_llm
      def parsing? = @state == :parsing
      def executing_tools? = @state == :executing_tools
      def persisting? = @state == :persisting

      def transition!(event)
        next_state = TRANSITIONS.dig(@state, event)
        raise IllegalTransitionError.new(@state, event) unless next_state

        record = { from: @state, to: next_state, event: event, at: Time.now.utc }
        @history << record
        @state = next_state
        record
      end

      def can_transition?(event)
        TRANSITIONS.dig(@state, event) != nil
      end
    end
  end
end
