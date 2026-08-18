# frozen_string_literal: true

require "yaml"

module Atlas
  module Gateway
    class ConfigLoader
      DEFAULT_PATH = "config/gateway/discord.yml"

      DiscordConfig = Struct.new(
        :token_env,
        :allowed_users,
        :pairing_enabled,
        :pairing_code,
        :worker_script,
        keyword_init: true
      )

      def initialize(config_root: nil, path: DEFAULT_PATH)
        @config_root = config_root || find_config_root
        @path = path
      end

      def load
        file = File.join(@config_root, @path)
        raise Error, "gateway config not found: #{file}" unless File.file?(file)

        raw = YAML.safe_load_file(file, permitted_classes: [Symbol])
        discord = raw.dig("gateway", "discord") || {}

        DiscordConfig.new(
          token_env: discord.fetch("token_env", "DISCORD_BOT_TOKEN"),
          allowed_users: Array(discord["allowed_users"]),
          pairing_enabled: discord.fetch("pairing_enabled", true),
          pairing_code: discord.fetch("pairing_code", "ATLAS-PAIR"),
          worker_script: discord.fetch("worker_script", "gems/atlas-gateway/bin/discord_worker.rb")
        )
      end

      def self.template
        File.read(File.expand_path("../../../../config/gateway/discord.yml", __dir__))
      rescue Errno::ENOENT
        <<~YAML
          gateway:
            discord:
              token_env: DISCORD_BOT_TOKEN
              allowed_users: []
              pairing_enabled: true
              pairing_code: ATLAS-PAIR
              worker_script: gems/atlas-gateway/bin/discord_worker.rb
        YAML
      end

      private

      def find_config_root
        dir = Dir.pwd
        5.times do
          return dir if File.directory?(File.join(dir, "config/gateway"))

          parent = File.dirname(dir)
          break if parent == dir

          dir = parent
        end
        Dir.pwd
      end
    end
  end
end
