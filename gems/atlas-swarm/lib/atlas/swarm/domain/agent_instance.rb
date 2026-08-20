# frozen_string_literal: true

module Atlas
  module Swarm
    class AgentInstance
      ATTRS = %i[id role team status last_heartbeat host pid].freeze
      DEFAULT_HEARTBEAT_TTL = 60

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

      def self.heartbeat_ttl
        Integer(ENV.fetch("ATLAS_SWARM_HEARTBEAT_TTL", DEFAULT_HEARTBEAT_TTL.to_s))
      rescue ArgumentError, TypeError
        DEFAULT_HEARTBEAT_TTL
      end

      def stale?(now: Time.now, ttl: self.class.heartbeat_ttl)
        heartbeat = parsed_heartbeat
        return true unless heartbeat

        (now - heartbeat) > ttl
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

      def parsed_heartbeat
        value = last_heartbeat
        return value if value.is_a?(Time)
        return value.to_time if value.respond_to?(:to_time)

        Time.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      def timestamp(value)
        return value.iso8601 if value.respond_to?(:iso8601)

        value
      end
    end
  end
end
