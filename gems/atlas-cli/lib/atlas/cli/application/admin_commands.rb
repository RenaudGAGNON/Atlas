# frozen_string_literal: true

require "thor"
require "atlas/admin"

module Atlas
  module CLI
    module Commands
      class Admin < Thor
        package_name "atlas admin"

        def self.exit_on_failure?
          true
        end

        desc "start", "Start the loopback operator UI (not a Hermes Admin clone)"
        option :bind, type: :string, default: "127.0.0.1", desc: "Bind address (loopback)"
        option :port, type: :numeric, default: 3847, desc: "Port"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def start
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          app = Atlas::Admin::App.new(db: db)
          bind = options[:bind]
          port = options[:port]
          puts "Atlas admin listening on http://#{bind}:#{port} (operator UI, loopback only)"
          Atlas::Admin::WebrickServer.new(app: app, bind: bind, port: port).start
        end
      end
    end
  end
end
