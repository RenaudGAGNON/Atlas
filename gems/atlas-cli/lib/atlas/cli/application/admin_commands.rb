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

        desc "start", "Start the private operator API + web shell"
        option :bind, type: :string, default: "127.0.0.1", desc: "Bind address"
        option :port, type: :numeric, default: 3847, desc: "Port"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        option :chat, type: :boolean, default: true, desc: "Enable web chat bridge"
        def start
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          ensure_runtime_events!(db)

          boot = Atlas::Boot.for(surface: :admin, config_root: Dir.pwd, load_mcp: false)
          event_bus = Atlas::Admin::RuntimeEventBus.new(profile: profile)
          chat = nil
          if options[:chat]
            store = Atlas::Runtime::SequelEventStore.new(
              db,
              on_flush: ->(rows) { event_bus.publish_rows(rows) }
            )
            require "atlas/admin/application/chat_bridge"
            chat = Atlas::Admin::ChatBridge.new(config_root: Dir.pwd, event_store: store, db: db)
          end

          app = Atlas::Admin::App.new(
            db: db,
            boot: boot,
            event_bus: event_bus,
            chat_bridge: chat,
            config_root: Dir.pwd
          )
          bind = options[:bind]
          port = options[:port]
          auth = ENV["ATLAS_OPERATOR_TOKEN"].to_s.empty? ? "open (set ATLAS_OPERATOR_TOKEN)" : "bearer"
          puts "Atlas operator listening on http://#{bind}:#{port} (auth: #{auth})"
          puts "  API  /v1/health  SPA  /app/  Chat SSE /v1/chat/stream"
          Atlas::Admin::OperatorServer.new(app: app, bind: bind, port: port).start
        end

        private

        def ensure_runtime_events!(db)
          return if db.table_exists?(:runtime_events)

          json_type = db.database_type == :postgres ? :jsonb : :json
          db.create_table?(:runtime_events) do
            primary_key :id
            String :session_id, null: false
            String :turn_id, null: false
            String :kind, null: false
            column :payload, json_type, null: false, default: "{}"
            DateTime :occurred_at, null: false
            index %i[session_id occurred_at]
          end
        end
      end
    end
  end
end
