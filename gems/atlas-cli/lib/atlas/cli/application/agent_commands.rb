# frozen_string_literal: true

require "thor"
require "json"
require "yaml"
require "fileutils"
require "time"

module Atlas
  module CLI
    module Commands
      class Agent < Thor
        package_name "atlas agent"

        desc "list", "List configured agents"
        def list
          registry = Atlas::Team::AgentRegistry.new
          registry.list.each do |agent|
            puts format(
              "%-16s role=%-12s trust=%-10s isolation=%-10s preset=%s",
              agent.id,
              agent.role,
              agent.trust.to_s.empty? ? "-" : agent.trust,
              agent.isolation.to_s.empty? ? "-" : agent.isolation,
              agent.permission_preset.to_s.empty? ? "-" : agent.permission_preset
            )
          end
        end

        desc "show ID", "Show agent definition + resolved security profile"
        option :surface, type: :string, default: "cli"
        def show(id)
          registry = Atlas::Team::AgentRegistry.new
          found = registry.find(id)
          abort(found.failure.message) if found.failure?

          agent = found.value!
          team = Atlas::Team::TeamRegistry.new
          role = begin
            team.role_profile(agent.role).value!
          rescue StandardError
            nil
          end
          profile = Atlas::Tools::SecurityProfile.from_agent(
            agent,
            role: role,
            surface: options[:surface].to_sym
          )

          payload = {
            "agent" => agent.to_h,
            "resolved_security_profile" => profile.to_h,
            "soul_present" => registry.soul_present?(agent)
          }
          puts YAML.dump(payload)
        end

        desc "export ID", "Export agent package (soul + yaml + skills refs)"
        option :out, type: :string, desc: "Output directory"
        def export(id)
          registry = Atlas::Team::AgentRegistry.new
          found = registry.find(id)
          abort(found.failure.message) if found.failure?

          agent = found.value!
          out = options[:out] || File.join(Dir.pwd, ".atlas/packages", agent.id)
          FileUtils.mkdir_p(out)
          File.write(File.join(out, "agent.yml"), YAML.dump("agent" => agent.to_h))
          soul = registry.load_soul(agent)
          File.write(File.join(out, "SOUL.md"), soul) unless soul.to_s.empty?
          skills = begin
            Atlas::Context::SkillCatalog.new.discover.map { |s| { "name" => s.name, "path" => s.path } }
          rescue StandardError
            []
          end
          File.write(
            File.join(out, "package.json"),
            JSON.pretty_generate(
              "format" => "atlas-agent-package",
              "version" => "0.1.0",
              "agent_id" => agent.id,
              "exported_at" => Time.now.utc.iso8601,
              "skills" => skills,
              "memory" => agent.memory
            )
          )
          puts "exported #{agent.id} → #{out}"
        end

        desc "import PATH", "Import agent package into config/agents"
        def import(path)
          yml = File.join(path, "agent.yml")
          abort("agent.yml missing") unless File.file?(yml)

          raw = YAML.safe_load_file(yml) || {}
          data = raw["agent"] || raw
          registry = Atlas::Team::AgentRegistry.new
          id = data["id"].to_s
          soul = File.file?(File.join(path, "SOUL.md")) ? File.read(File.join(path, "SOUL.md")) : nil
          if File.file?(File.join(Dir.pwd, "config/agents", "#{id}.yml"))
            registry.update!(id, data.merge("soul" => soul))
          else
            registry.create!(data.merge("soul" => soul, "id" => id))
          end
          puts "imported agent #{id}"
        end
      end

      class Update < Thor
        package_name "atlas update"

        desc "check", "Inspect install health before update"
        option :json, type: :boolean, default: false
        def check
          checks = Atlas::CLI::Doctor.run
          migrations = Dir.glob(File.join(Dir.pwd, "db/migrations/*.rb")).map { |p| File.basename(p) }.sort
          payload = {
            doctor: checks.map { |c| { name: c.name, status: c.status, message: c.message } },
            migrations: migrations,
            gemfile_lock: File.file?(File.join(Dir.pwd, "Gemfile.lock")),
            atlas_home: ENV.fetch("ATLAS_HOME", File.expand_path("~/.atlas"))
          }
          if options[:json]
            puts JSON.pretty_generate(payload)
          else
            puts "update check"
            payload[:doctor].each { |c| puts "  [#{c[:status]}] #{c[:name]} #{c[:message]}" }
            puts "  migrations=#{payload[:migrations].size} gemfile_lock=#{payload[:gemfile_lock]}"
          end
        end
      end

      class Egress < Thor
        package_name "atlas egress"

        desc "start PROFILE", "Start local egress HTTP proxy for a network profile"
        option :bind, type: :string, default: "127.0.0.1"
        option :port, type: :numeric, default: 19_443
        def start(profile_id)
          profile = Atlas::Tools::NetworkProfile.load(profile_id)
          proxy = Atlas::Tools::Egress::HttpProxy.new(
            profile: profile,
            bind: options[:bind],
            port: options[:port],
            audit: ->(e) { warn "[egress] #{e.decision} #{e.host} (#{e.reason})" }
          )
          proxy.start
          puts "Egress proxy listening on #{proxy.proxy_url} profile=#{profile.id}"
          puts "Ctrl+C to stop"
          sleep
        rescue Interrupt
          proxy&.stop
          puts "stopped"
        end

        desc "check PROFILE HOST", "Check whether HOST is allowed by PROFILE"
        def check(profile_id, host)
          profile = Atlas::Tools::NetworkProfile.load(profile_id)
          ok = profile.host_allowed?(host)
          puts(ok ? "ALLOW #{host}" : "DENY #{host}")
          exit(ok ? 0 : 1)
        end
      end
    end
  end
end
