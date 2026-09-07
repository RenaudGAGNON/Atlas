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
               begin
                 Sequel.connect(url)
               rescue LoadError, Sequel::AdapterNotFound
                 warn "[atlas] DATABASE_URL adapter unavailable — falling back to sqlite profile DB"
                 sqlite_path = Profile.root(profile).join("atlas.db")
                 Sequel.sqlite(sqlite_path.to_s)
               end
             else
               sqlite_path = Profile.root(profile).join("atlas.db")
               Sequel.sqlite(sqlite_path.to_s)
             end

        enable_postgres_json!(db)
        Atlas::Mission::MissionDb.migrate!(db)
        Atlas::Swarm::SwarmDb.migrate!(db)
      end

      def enable_postgres_json!(db)
        Atlas::Runtime::SequelSupport.enable_postgres_json!(db)
      end
      module_function :enable_postgres_json!
    end

    module Doctor
      Check = Data.define(:name, :status, :message)

      module_function

      def run
        checks = [
          check_yjit,
          check_llm_provider,
          check_active_stubs,
          check_postgres,
          check_redis,
          check_qdrant,
          check_firecracker
        ]
        checks << check_neo4j if neo4j_configured?
        checks
      end

      def check_llm_provider
        if Atlas::Runtime::ProviderFactory.llm_configured?
          provider = if Atlas::Runtime::ProviderFactory.openrouter_configured?
                       "OpenRouter"
                     else
                       "OpenAI"
                     end
          Check.new(name: "llm", status: :ok, message: "#{provider} API key configured")
        elsif Atlas::Runtime::ProviderFactory.dev_mock?
          Check.new(name: "llm", status: :warn, message: "ATLAS_DEV_MOCK=1 — MockProvider active")
        elsif Atlas::Runtime::ProviderFactory.require_llm?
          Check.new(name: "llm", status: :fail, message: "ATLAS_REQUIRE_LLM=1 but no OPENROUTER/OPENAI key")
        else
          Check.new(name: "llm", status: :warn, message: "No LLM key — MockProvider fallback (set OPENROUTER_API_KEY)")
        end
      end

      def check_active_stubs
        stubs = []
        stubs << "RunMission uses StubLlmProvider without ATLAS_DEV_MOCK" if stub_mission_risk?
        stubs << "shell AutoApprove disabled — set ATLAS_AUTO_APPROVE=1 for solo dev" unless ENV["ATLAS_AUTO_APPROVE"] == "1"

        if stubs.empty?
          Check.new(name: "stubs", status: :ok, message: "No production stub warnings")
        else
          Check.new(name: "stubs", status: :warn, message: stubs.join("; "))
        end
      end

      def stub_mission_risk?
        !Atlas::Runtime::ProviderFactory.llm_configured? && ENV["ATLAS_DEV_MOCK"] != "1"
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

      def check_firecracker
        require "atlas/tools"
        sandbox = Atlas::Tools::Sandbox::MicrovmSandbox.new
        if sandbox.available?
          Check.new(name: "firecracker", status: :ok, message: "microVM ready (KVM + firecracker + kernel + rootfs)")
        else
          miss = sandbox.missing.join(", ")
          Check.new(
            name: "firecracker",
            status: :warn,
            message: "microVM not ready: #{miss}. Run: bin/install-firecracker (needs /dev/kvm)"
          )
        end
      rescue StandardError => e
        Check.new(name: "firecracker", status: :warn, message: e.message)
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
