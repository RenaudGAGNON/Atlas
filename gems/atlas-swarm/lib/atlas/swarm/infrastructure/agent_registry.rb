# frozen_string_literal: true

require "securerandom"
require "socket"

module Atlas
  module Swarm
    class AgentRegistry
      TABLE = :swarm_agents

      def initialize(db)
        @db = db
      end

      def register(role:, team:, id: nil, status: "idle")
        agent_id = (id || SecureRandom.uuid).to_s
        persist(agent_id, attributes(agent_id, role, team, status))
        find(agent_id)
      end

      def heartbeat(id)
        updated = @db[TABLE].where(id: id.to_s).update(last_heartbeat: Time.now.utc)
        return nil if updated.zero?

        find(id)
      end

      def mark_busy(id)
        @db[TABLE].where(id: id.to_s).update(status: "busy", last_heartbeat: Time.now.utc)
      end

      def mark_idle(id)
        @db[TABLE].where(id: id.to_s).update(status: "idle", last_heartbeat: Time.now.utc)
      end

      def find(id)
        row = @db[TABLE][id: id.to_s]
        return nil unless row

        AgentInstance.new(**row.slice(*AgentInstance::ATTRS))
      end

      def list
        @db[TABLE].order(:role, :id).all.map { |row| AgentInstance.new(**row.slice(*AgentInstance::ATTRS)) }
      end

      private

      def attributes(agent_id, role, team, status)
        now = Time.now.utc
        {
          id: agent_id,
          role: role.to_s,
          team: team.to_s,
          status: status.to_s,
          host: Socket.gethostname,
          pid: Process.pid,
          last_heartbeat: now,
          created_at: now
        }
      end

      def persist(agent_id, row)
        existing = @db[TABLE][id: agent_id]
        if existing
          @db[TABLE].where(id: agent_id).update(row.except(:created_at))
        else
          @db[TABLE].insert(row)
        end
      end
    end
  end
end
