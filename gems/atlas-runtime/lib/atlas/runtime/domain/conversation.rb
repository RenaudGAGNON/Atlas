# frozen_string_literal: true

module Atlas
  module Runtime
    class Conversation
      attr_reader :session_id, :messages, :turns

      def initialize(session_id:, messages: [])
        @session_id = session_id
        @messages = messages.dup
        @turns = []
      end

      def append_user(content)
        @messages << { role: :user, content: content.freeze }
      end

      def append_assistant(content)
        @messages << { role: :assistant, content: content.freeze }
      end

      def append_tool_results(results)
        results.each do |result|
          @messages << {
            role: :tool,
            tool_call_id: result[:tool_call_id],
            content: result[:content].freeze
          }
        end
      end

      def record_turn(turn)
        @turns << turn
      end
    end
  end
end
