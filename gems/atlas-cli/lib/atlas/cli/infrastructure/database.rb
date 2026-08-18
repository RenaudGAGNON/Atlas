# frozen_string_literal: true

require "sequel"
require "socket"
require "uri"
require "atlas/mission"
require "atlas/swarm"

module Atlas
  module CLI
    module Database
      module_function

      def connect(profile: Profile.name)
        Profile.ensure!(profile)
        url = ENV.fetch("DATABASE_URL", nil)
        db = if url && !url.empty?
               Sequel.connect(url)
             else
               sqlite_path = Profile.root(profile).join("atlas.db")
               Sequel.sqlite(sqlite_path.to_s)
             end

        Atlas::Mission::MissionDb.migrate!(db)
        Atlas::Swarm::SwarmDb.migrate!(db)
      end
    end

    module Doctor
      Check = Data.define(:name, :status, :message)

      module_function

      def run
        checks = [
          check_yjit,
          check_postgres,
          check_redis,
          check_qdrant
        ]
        checks << check_neo4j if neo4j_configured?
        checks
      end

      def check_yjit
        enabled = defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?
        Check.new(
          name: "yjit",
          status: enabled ? :ok : :warn,
          message: enabled ? "YJIT enabled" : "YJIT disabled (set RUBY_YJIT_ENABLE=1)"
        )
      end

      def check_postgres
        url = ENV.fetch("DATABASE_URL", "postgres://atlas:atlas@localhost:5432/atlas_dev")
        uri = URI.parse(url)
        host = uri.host || "localhost"
        port = uri.port || 5432
        reachable = tcp_reachable?(host, port)
        Check.new(
          name: "postgres",
          status: reachable ? :ok : :warn,
          message: if reachable
                     "PostgreSQL reachable at #{host}:#{port}"
                   else
                     "PostgreSQL unreachable (docker compose up -d)"
                   end
        )
      rescue StandardError => e
        Check.new(name: "postgres", status: :warn, message: e.message)
      end

      def check_redis
        url = ENV.fetch("REDIS_URL", "redis://localhost:6379/0")
        uri = URI.parse(url)
        host = uri.host || "localhost"
        port = uri.port || 6379
        reachable = tcp_reachable?(host, port)
        Check.new(
          name: "redis",
          status: reachable ? :ok : :warn,
          message: reachable ? "Redis reachable at #{host}:#{port}" : "Redis unreachable (optional)"
        )
      rescue StandardError => e
        Check.new(name: "redis", status: :warn, message: e.message)
      end

      def check_qdrant
        url = ENV.fetch("QDRANT_URL", "http://localhost:6333")
        uri = URI.parse(url)
        host = uri.host || "localhost"
        port = uri.port || 6333
        reachable = tcp_reachable?(host, port)
        Check.new(
          name: "qdrant",
          status: reachable ? :ok : :skip,
          message: reachable ? "Qdrant reachable" : "Qdrant optional (not running)"
        )
      rescue StandardError => e
        Check.new(name: "qdrant", status: :skip, message: e.message)
      end

      def check_neo4j
        uri = ENV.fetch("NEO4J_URI", "")
        parsed = URI.parse(uri)
        host = parsed.host || "localhost"
        port = parsed.port || 7474
        reachable = tcp_reachable?(host, port == 7687 ? 7474 : port)
        Check.new(
          name: "neo4j",
          status: reachable ? :ok : :warn,
          message: reachable ? "Neo4j reachable at #{host}:#{port}" : "Neo4j unreachable (docker compose --profile optional up -d)"
        )
      rescue StandardError => e
        Check.new(name: "neo4j", status: :warn, message: e.message)
      end

      def neo4j_configured?
        uri = ENV.fetch("NEO4J_URI", "")
        !uri.strip.empty?
      end

      def tcp_reachable?(host, port, timeout: 1.0)
        Socket.tcp(host, port, connect_timeout: timeout).close
        true
      rescue StandardError
        false
      end
    end
  end
end
