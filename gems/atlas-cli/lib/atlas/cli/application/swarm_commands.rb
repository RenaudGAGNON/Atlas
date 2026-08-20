# frozen_string_literal: true

require "json"
require "thor"
require "atlas/swarm"

module Atlas
  module CLI
    module Commands
      class Swarm < Thor
        package_name "atlas swarm"

        def self.exit_on_failure?
          true
        end

        desc "status", "Show local Swarm lite agents and offers (heartbeat TTL; same-host only)"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        option :mission, type: :string, desc: "Filter offers by mission id"
        def status
          db = connect_db
          report = Atlas::Swarm::SwarmStatus.new(db).call(mission_id: options[:mission])
          puts JSON.generate(report)
        end

        desc "register", "Register a local agent instance and write a heartbeat"
        option :role, type: :string, required: true, desc: "Agent role (e.g. developer)"
        option :team, type: :string, required: true, desc: "Team id (e.g. dev)"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def register
          db = connect_db
          result = Atlas::Swarm::RegisterAgent.new(db).call(role: options[:role], team: options[:team])
          abort(result.failure.message) if result.failure?

          agent = result.value!
          puts JSON.generate(agent.to_h.merge(discovery: false, multi_host: false))
        end

        private

        def connect_db
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          Database.connect(profile: profile)
        end
      end
    end
  end
end
