# frozen_string_literal: true

module Atlas
  module Gateway
    class SessionRegistry
      DEFAULT_IDLE_TTL = 1800

      def initialize(idle_ttl: nil)
        @sessions = {}
        @models = {}
        @active_turns = {}
        @last_active = {}
        @owners = {}
        @idle_ttl = (idle_ttl || ENV.fetch("ATLAS_GATEWAY_IDLE_TTL", DEFAULT_IDLE_TTL)).to_i
      end

      def session_id_for(user_id:)
        key = user_id.to_s
        expire_idle!(key)
        touch!(key)
        @sessions[key] ||= SecureRandom.uuid
      end

      def reset_session!(user_id:)
        key = user_id.to_s
        @sessions[key] = SecureRandom.uuid
        @active_turns.delete(key)
        @owners.delete(key)
        touch!(key)
        @sessions[key]
      end

      def owner_for(user_id:)
        @owners[user_id.to_s] || {}
      end

      def set_owner!(user_id:, team:, role:, escalate_count: 0, summary: nil, agent_id: nil, memory_scope: nil)
        current = @owners[user_id.to_s] || {}
        @owners[user_id.to_s] = {
          team: team.to_s,
          role: role.to_s,
          escalate_count: escalate_count.to_i,
          summary: summary,
          agent_id: (agent_id || current[:agent_id])&.to_s,
          memory_scope: (memory_scope || current[:memory_scope])&.to_s
        }.compact
        touch!(user_id.to_s)
        @owners[user_id.to_s]
      end

      def model_for(user_id:, default: "openrouter/auto")
        @models[user_id.to_s] || default
      end

      def set_model!(user_id:, model:)
        @models[user_id.to_s] = model
        touch!(user_id.to_s)
      end

      def track_turn!(user_id:, turn_id:)
        key = user_id.to_s
        @active_turns[key] = turn_id
        touch!(key)
      end

      def clear_turn!(user_id:)
        @active_turns.delete(user_id.to_s)
      end

      def active_turn_id(user_id:)
        @active_turns[user_id.to_s]
      end

      private

      def touch!(key)
        @last_active[key] = Time.now.to_i
      end

      def expire_idle!(key)
        last = @last_active[key]
        return unless last
        return if Time.now.to_i - last < @idle_ttl

        @sessions.delete(key)
        @active_turns.delete(key)
        @owners.delete(key)
        @last_active.delete(key)
      end
    end
  end
end

require "securerandom"
