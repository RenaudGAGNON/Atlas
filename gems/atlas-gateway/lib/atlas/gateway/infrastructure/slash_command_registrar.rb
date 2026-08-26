# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Gateway
    class SlashCommandRegistrar
      include Atlas::Types::ResultMixin

      API_ROOT = "https://discord.com/api/v10"
      COMMANDS = [
        { name: "new", description: "Start a new Atlas session", type: 1 },
        {
          name: "model",
          description: "Select model for the current session",
          type: 1,
          options: [
            { name: "model", description: "Model name", type: 3, required: true }
          ]
        },
        { name: "stop", description: "Stop the active Atlas turn", type: 1 },
        {
          name: "team",
          description: "Select Atlas service/team for this session",
          type: 1,
          options: [
            { name: "team", description: "Team or service id (dev, marketing, improvement)", type: 3, required: true }
          ]
        },
        { name: "usage", description: "Show token usage for the session", type: 1 },
        { name: "compress", description: "Compress the active chat thread into a summary artifact", type: 1 }
      ].freeze

      def initialize(
        application_id: ENV.fetch("DISCORD_APPLICATION_ID", nil),
        token: ENV.fetch("DISCORD_BOT_TOKEN", nil),
        http: Net::HTTP
      )
        @application_id = application_id.to_s.strip
        @token = token.to_s.strip
        @http_class = http
      end

      def credentials?
        !@application_id.empty? && !@token.empty?
      end

      def call
        return success(skipped: true, reason: :missing_credentials, names: []) unless credentials?

        response = put_commands
        unless response.is_a?(Net::HTTPSuccess)
          return failure(Error.new("Discord API error #{response.code}: #{response.body}"))
        end

        names = registered_names(response.body)
        success(skipped: false, names: names, count: names.size)
      rescue StandardError => e
        failure(Error.new("Discord slash registration failed: #{e.message}"))
      end

      private

      def put_commands
        uri = URI("#{API_ROOT}/applications/#{@application_id}/commands")
        @http_class.start(
          uri.host,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: 2.0,
          read_timeout: 5.0
        ) do |http|
          request = Net::HTTP::Put.new(uri)
          request["Authorization"] = "Bot #{@token}"
          request["Content-Type"] = "application/json"
          request.body = JSON.generate(COMMANDS)
          http.request(request)
        end
      end

      def registered_names(body)
        parsed = JSON.parse(body)
        Array(parsed).map { |cmd| cmd["name"] || cmd[:name] }.compact
      rescue JSON::ParserError
        []
      end
    end
  end
end
