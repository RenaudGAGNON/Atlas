# frozen_string_literal: true

require "thor"
require "json"
require "yaml"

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
