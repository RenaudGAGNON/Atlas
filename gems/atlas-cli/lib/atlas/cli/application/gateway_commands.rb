# frozen_string_literal: true

require "atlas/gateway"

module Atlas
  module CLI
    module GatewayCommands
      module_function

      def setup_instructions
        puts "Atlas Discord Gateway setup"
        puts
        puts "1. Create a Discord bot at https://discord.com/developers/applications"
        puts "2. Enable Message Content Intent and Direct Messages"
        puts "3. Export your bot token:"
        puts "     export DISCORD_BOT_TOKEN=your_token_here"
        puts "4. Copy config template to config/gateway/discord.yml (see below)"
        puts "5. Add your Discord user ID to allowed_users after pairing"
        puts
        puts "Pairing: unknown users receive instructions with the pairing_code from config."
        puts "Multi-profile: use `atlas gateway start -p NAME` to isolate profile state."
        puts
        puts "--- config/gateway/discord.yml template ---"
        puts Atlas::Gateway::ConfigLoader.template
      end

      def start(profile: nil, worker_script: nil)
        profile ||= Profile.name
        ENV["ATLAS_PROFILE"] = profile
        Profile.ensure!(profile)

        config_root = find_config_root
        bundle = Atlas::Gateway::Bootstrap.build(
          config_root: config_root,
          worker_script: worker_script
        )

        warn "Starting Discord gateway (profile #{profile})…"
        bundle[:start_gateway].call
      end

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
