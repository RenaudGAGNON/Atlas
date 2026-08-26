# frozen_string_literal: true

require "yaml"

module Atlas
  module Team
    class OrgRegistry
      include Atlas::Types::ResultMixin

      def initialize(config_root: nil)
        @config_root = config_root || default_config_root
        @services = nil
        @max_subagent_depth = 2
        @max_escalations = 1
      end

      def find(service_id)
        load!
        service = @services[service_id.to_s]
        return failure(Atlas::Types::NotFoundError.new("service #{service_id} not found")) unless service

        success(service)
      end

      def for_team(team_id)
        load!
        @services.values.find { |service| service.team == team_id.to_s }
      end

      def resolve_channel(channel_id)
        load!
        @services.values.find { |service| service.discord_channels.include?(channel_id.to_s) }
      end

      def default_service
        load!
        @services["dev"] || @services.values.first
      end

      def max_subagent_depth
        load!
        @max_subagent_depth
      end

      def max_escalations
        load!
        @max_escalations
      end

      def list
        load!
        @services.values
      end

      private

      def load!
        return if @services

        path = File.join(@config_root, "config/org.yml")
        raw = File.file?(path) ? YAML.safe_load_file(path) : {}
        org = raw["org"] || {}
        @max_subagent_depth = Integer(org["max_subagent_depth"] || 2)
        @max_escalations = Integer(org["max_escalations"] || 1)
        @services = {}
        Array(org["services"]).each do |row|
          service = ServiceDefinition.new(
            id: row["id"] || row[:id],
            team: row["team"] || row[:team],
            orchestrator_role: row["orchestrator_role"] || row[:orchestrator_role],
            discord_channels: row["discord_channels"] || row[:discord_channels],
            escalation_order: row["escalation_order"] || row[:escalation_order]
          )
          @services[service.id] = service
        end
      end

      def default_config_root
        env = ENV.fetch("ATLAS_ROOT", nil)
        return File.expand_path(env) if env && !env.empty?

        candidate = File.expand_path("../../../../../..", __dir__)
        File.directory?(File.join(candidate, "config")) ? candidate : Dir.pwd
      end
    end
  end
end
