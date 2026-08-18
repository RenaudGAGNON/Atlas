# frozen_string_literal: true

require "securerandom"

module Atlas
  module Gateway
    class SessionRegistry
      def initialize
        @sessions = {}
        @models = {}
        @active_turns = {}
      end

      def session_id_for(user_id:)
        key = user_id.to_s
        @sessions[key] ||= SecureRandom.uuid
      end

      def reset_session!(user_id:)
        key = user_id.to_s
        @sessions[key] = SecureRandom.uuid
        @active_turns.delete(key)
        @sessions[key]
      end

      def model_for(user_id:, default: "gpt-4o-mini")
        @models[user_id.to_s] || default
      end

      def set_model!(user_id:, model:)
        @models[user_id.to_s] = model
      end

      def track_turn!(user_id:, turn_id:)
        @active_turns[user_id.to_s] = turn_id
      end

      def clear_turn!(user_id:)
        @active_turns.delete(user_id.to_s)
      end

      def active_turn_id(user_id:)
        @active_turns[user_id.to_s]
      end
    end
  end
end
