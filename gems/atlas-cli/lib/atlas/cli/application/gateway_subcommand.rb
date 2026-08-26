# frozen_string_literal: true

require "thor"

module Atlas
  module CLI
    module Commands
      class Gateway < Thor
        desc "start", "Start Discord gateway (blocks in reactor)"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        option :worker, type: :string, desc: "Override discord worker script path"
        def start
          GatewayCommands.start(profile: options[:profile], worker_script: options[:worker])
        end

        desc "setup", "Print pairing instructions and config template"
        def setup
          GatewayCommands.setup_instructions
        end

        desc "preflight", "Validate DISCORD_BOT_TOKEN against Discord API (never CI)"
        def preflight
          code = GatewayCommands.preflight
          exit(code) unless code.zero?
        end
      end
    end
  end
end
