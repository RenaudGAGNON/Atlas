# frozen_string_literal: true

require "sequel"
require "socket"
require "uri"
require "fileutils"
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
          check_firecracker,
          check_kern,
          check_desktop
        ]
        checks << check_neo4j if neo4j_configured?
        checks
      end

      # EPIC-63 — bounded repairs (dry-run by default).
      def repair(dry_run: true)
        plan = []
        checks = run
        checks.each do |check|
          next unless %i[warn fail].include?(check.status)

          plan << repair_action_for(check)
        end
        plan.compact!

        applied = []
        unless dry_run
          plan.each do |action|
            applied << apply_repair(action)
          end
        end

        { dry_run: dry_run, plan: plan, applied: applied }
      end

      def repair_action_for(check)
        case check.name.to_s
        when "stubs"
          { id: "enable_auto_approve_hint", check: check.name, action: "set ATLAS_AUTO_APPROVE=1 for solo", destructive: false }
        when "postgres"
          { id: "start_postgres_hint", check: check.name, action: "docker compose up -d", destructive: false }
        when "redis"
          { id: "start_redis_hint", check: check.name, action: "docker compose up -d", destructive: false }
        when "firecracker"
          { id: "install_firecracker_hint", check: check.name, action: "bin/install-firecracker", destructive: false }
        else
          { id: "noop_#{check.name}", check: check.name, action: check.message, destructive: false }
        end
      end

      def apply_repair(action)
        # Only non-destructive config snapshots for now
        backup_dir = File.join(ENV.fetch("ATLAS_HOME", File.expand_path("~/.atlas")), "backups")
        FileUtils.mkdir_p(backup_dir)
        stamp = Time.now.utc.strftime("%Y%m%d%H%M%S")
        note = File.join(backup_dir, "doctor-#{stamp}.txt")
        File.write(note, "#{action[:id]}: #{action[:action]}\n")
        action.merge(backup: note, status: "noted")
      end
      module_function :repair, :repair_action_for, :apply_repair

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

      def check_kern
        require "atlas/tools"
        kern = Atlas::Tools::Sandbox::KernSandbox.new
        if kern.available?
          Check.new(name: "kern", status: :ok, message: "kern available (preferred container sandbox)")
        else
          Check.new(
            name: "kern",
            status: :warn,
            message: "kern missing — install: curl -fsSL https://raw.githubusercontent.com/getkern/kern/main/install.sh | sh"
          )
        end
      rescue StandardError => e
        Check.new(name: "kern", status: :warn, message: e.message)
      end

      def check_desktop
        require "atlas/tools"
        driver = Atlas::Tools::Desktop.resolve
        if driver.available?
          caps = driver.respond_to?(:capabilities) ? driver.capabilities.join(",") : "ok"
          backend = driver.respond_to?(:backend) ? driver.backend : driver.class.name
          Check.new(name: "desktop", status: :ok, message: "Computer Use #{backend} (#{caps})")
        else
          Check.new(
            name: "desktop",
            status: :skip,
            message: "Computer Use unavailable (set DISPLAY + import/xdotool, or ATLAS_DESKTOP_DRIVER=x11)"
          )
        end
      rescue StandardError => e
        Check.new(name: "desktop", status: :skip, message: e.message)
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
