# frozen_string_literal: true

module Atlas
  module Swarm
    class AgentInstance
      ATTRS = %i[id role team status last_heartbeat host pid].freeze

      attr_reader(*ATTRS)

      def initialize(**attrs)
        @id = attrs[:id].to_s
        @role = attrs[:role].to_s
        @team = attrs[:team].to_s
        @status = attrs[:status].to_s
        @last_heartbeat = attrs[:last_heartbeat]
        @host = attrs[:host].to_s
        @pid = attrs[:pid]
      end

      def to_h
        {
          id: id,
          role: role,
          team: team,
          status: status,
          last_heartbeat: timestamp(last_heartbeat),
          host: host,
          pid: pid
        }
      end

      private

      def timestamp(value)
        return value.iso8601 if value.respond_to?(:iso8601)

        value
      end
    end
  end
end
