# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Gateway
    # Opt-in Discord REST check. Never called from CI. Does not print the token.
    class LivePreflight
      include Atlas::Types::ResultMixin

      API_ROOT = "https://discord.com/api/v10"
      ENV_FILE = ".env"

      def initialize(
        token: ENV.fetch("DISCORD_BOT_TOKEN", nil),
        application_id: ENV.fetch("DISCORD_APPLICATION_ID", nil),
        http: Net::HTTP
      )
        @token = token.to_s.strip
        @application_id = application_id.to_s.strip
        @http_class = http
      end

      def self.load_env_file(path = ENV_FILE)
        return unless path && File.file?(path)

        File.foreach(path) do |line|
          stripped = line.strip
          next if stripped.empty? || stripped.start_with?("#")

          key, value = stripped.split("=", 2)
          next if key.nil? || value.nil?

          key = key.strip
          value = value.strip.gsub(/\A["']|["']\z/, "")
          ENV[key] = value if ENV[key].to_s.empty?
        end
      end

      def self.report(payload)
        lines = ["Discord token OK — bot #{payload[:username]} (#{payload[:bot_id]})"]
        if payload[:commands_skipped]
          lines << "DISCORD_APPLICATION_ID missing — slash command list skipped"
        elsif payload[:commands_warning]
          lines << payload[:commands_warning]
        else
          names = Array(payload[:commands])
          lines << (names.empty? ? "No slash commands registered yet (they register on gateway start)" : "Slash commands: #{names.join(', ')}")
        end
        lines.join("\n")
      end

      def self.remaining_live_steps
        <<~TEXT
          Remaining live steps (manual — not CI):
          1. Enable Message Content Intent on the bot; invite with bot + applications.commands.
          2. Add your Discord user ID to allowed_users in config/gateway/discord.yml, or DM the pairing_code.
          3. RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas gateway start
             Expect: Discord slash commands registered (if APPLICATION_ID) then Discord gateway ready.
          4. DM the bot from an unknown user → pairing instructions only.
          5. DM the pairing_code (default ATLAS-PAIR) → paired for this process; persist via allowed_users.
          6. DM a real message → MockProvider replies "Atlas gateway reply." (or your LLM if OPENAI_API_KEY is set).
          7. Slash /new /model /usage. /stop interrupts an active turn (mock replies are instant → often "No active turn").
          8. Optional notify: REDIS_URL + DISCORD_NOTIFY_CHANNEL, then in another terminal:
             bundle exec ruby exe/atlas workflow run examples/workflows/gmail_triage.yml
          9. Kill the discord_worker PID — gateway should respawn (max 3).
          Full runbook: docs/epics/EPIC-21-hardening.md
        TEXT
      end

      def call
        return failure(Error.new("DISCORD_BOT_TOKEN is required")) if @token.empty?

        me = get("/users/@me")
        unless me.is_a?(Net::HTTPSuccess)
          return failure(Error.new("Discord API error #{me.code}: token rejected or unreachable"))
        end

        identity = parse_json(me.body)
        payload = {
          bot_id: identity["id"],
          username: identity["username"],
          application_id: @application_id.empty? ? nil : @application_id,
          commands: [],
          commands_skipped: @application_id.empty?
        }

        unless @application_id.empty?
          listed = get("/applications/#{@application_id}/commands")
          if listed.is_a?(Net::HTTPSuccess)
            payload[:commands] = Array(parse_json(listed.body)).filter_map do |cmd|
              cmd["name"] if cmd.is_a?(Hash)
            end
          else
            payload[:commands_warning] = "slash list failed (#{listed.code})"
          end
        end

        success(payload)
      rescue StandardError => e
        failure(Error.new("Discord live preflight failed: #{e.message}"))
      end

      private

      def get(path)
        uri = URI("#{API_ROOT}#{path}")
        @http_class.start(
          uri.host,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: 2.0,
          read_timeout: 5.0
        ) do |http|
          request = Net::HTTP::Get.new(uri)
          request["Authorization"] = "Bot #{@token}"
          http.request(request)
        end
      end

      def parse_json(body)
        JSON.parse(body)
      rescue JSON::ParserError
        {}
      end
    end
  end
end
