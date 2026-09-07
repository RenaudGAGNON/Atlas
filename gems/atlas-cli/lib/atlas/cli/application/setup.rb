# frozen_string_literal: true

require "fileutils"
require "yaml"

module Atlas
  module CLI
    class Setup
      Result = Data.define(:steps, :next_commands)

      def initialize(repo_root: Dir.pwd)
        @repo_root = repo_root
      end

      def call(solo: false, docker: false, optional: false, discord_channel: nil, team: "dev")
        steps = []
        steps << env_step
        steps << profile_step
        steps << solo_step if solo
        steps << docker_step(optional: optional) if docker
        steps << discord_step(discord_channel, team) if discord_channel && !discord_channel.to_s.empty?
        Result.new(steps: steps, next_commands: next_commands(solo: solo))
      end

      private

      def env_step
        status = EnvFile.copy_example!(@repo_root)
        case status
        when :created then { name: "env", status: :ok, message: ".env created from .env.example" }
        when :exists then { name: "env", status: :ok, message: ".env already present (not overwritten)" }
        else { name: "env", status: :warn, message: ".env.example missing" }
        end
      end

      def profile_step
        dir = Profile.ensure!
        { name: "profile", status: :ok, message: "profile #{Profile.name} at #{dir}" }
      end

      def solo_step
        path = File.join(@repo_root, ".env")
        EnvFile.set_var!(path, "ATLAS_DEV_MOCK", "1")
        EnvFile.set_var!(path, "ATLAS_AUTO_APPROVE", "1")
        { name: "solo", status: :ok, message: "mock LLM + auto-approve (ATLAS_DEV_MOCK / ATLAS_AUTO_APPROVE)" }
      end

      def docker_step(optional:)
        args = ["docker", "compose", "up", "-d"]
        args += ["--profile", "optional"] if optional
        ok = system(*args, chdir: @repo_root, out: File::NULL, err: File::NULL)
        if ok
          msg = optional ? "compose up (postgres, redis, qdrant, neo4j)" : "compose up (postgres, redis)"
          { name: "docker", status: :ok, message: msg }
        else
          { name: "docker", status: :warn, message: "docker compose failed — SQLite profile DB remains available" }
        end
      end

      def discord_step(channel_id, team)
        path = File.join(@repo_root, "config/org.yml")
        raw = YAML.safe_load_file(path) || {}
        services = Array(raw.dig("org", "services"))
        target = services.find { |row| row["id"].to_s == team.to_s || row["team"].to_s == team.to_s }
        return { name: "discord", status: :warn, message: "unknown team #{team} in config/org.yml" } unless target

        channels = Array(target["discord_channels"]).map(&:to_s)
        channels << channel_id.to_s unless channels.include?(channel_id.to_s)
        target["discord_channels"] = channels
        File.write(path, YAML.dump(raw))
        { name: "discord", status: :ok, message: "channel #{channel_id} → team #{target['team']}" }
      end

      def next_commands(solo:)
        cmds = ["atlas doctor"]
        cmds << "bin/install-firecracker            # microVM for untrusted agents"
        if solo
          cmds << "atlas chat --team dev"
        else
          cmds << "Set OPENROUTER_API_KEY in .env (unless already set)"
          cmds << "atlas chat --team dev --as architect"
        end
        cmds << "atlas gateway setup                 # Discord (optional)"
        cmds << "atlas gateway preflight && atlas gateway start"
        cmds
      end
    end
  end
end
