# frozen_string_literal: true

require "thor"
require "digest/sha2"
require "json"
require "time"

module Atlas
  module CLI
    module Commands
      class Replay < Thor
        desc "session SESSION_ID", "Replay FSM transitions from runtime_events"
        option :profile, aliases: "-p", type: :string
        def session(session_id)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          unless db.table_exists?(:runtime_events)
            abort("runtime_events table missing — run with DATABASE_URL or migrate")
          end

          store = Atlas::Runtime::SequelEventStore.new(db)
          result = Atlas::Runtime::ReplaySession.new(event_store: store).call(session_id: session_id)
          abort(result.failure.message) if result.failure?

          payload = result.value!
          puts JSON.pretty_generate(payload)
        end
      end

      class Approve < Thor
        desc "list", "List pending approval requests"
        option :profile, aliases: "-p", type: :string
        def list
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          approval = Atlas::Supervisor::DurableHumanApproval.new(db)
          rows = approval.list_pending
          if rows.empty?
            puts "No pending approvals"
            return
          end

          rows.each do |row|
            puts "#{row[:id]} #{row[:action]} digest=#{row[:action_digest][0, 12]}"
          end
        end

        desc "resolve REQUEST_ID DECISION", "Resolve approval (approve|deny)"
        option :profile, aliases: "-p", type: :string
        option :reason, type: :string, default: ""
        def resolve(request_id, decision)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          approval = Atlas::Supervisor::DurableHumanApproval.new(db)
          approved = decision.to_s == "approve"
          result = approval.resolve(request_id: request_id, approved: approved, reason: options[:reason])
          puts JSON.generate(result)
        end
      end

      class Credentials < Thor
        desc "scopes", "List credential scopes (broker)"
        option :agent, type: :string, default: "", desc: "Agent id"
        def scopes
          agent_id = options[:agent].to_s
          scopes =
            if agent_id.empty?
              []
            else
              registry = Atlas::Team::AgentRegistry.new
              found = registry.find(agent_id)
              found.failure? ? [] : Array(found.value!.credential_scopes)
            end
          puts(scopes.empty? ? "(none)" : scopes.join("\n"))
        end

        desc "mint SCOPE", "Mint a scoped credential handle (dry-run by default)"
        option :agent, type: :string, required: true
        option :dry_run, type: :boolean, default: true
        def mint(scope)
          registry = Atlas::Team::AgentRegistry.new
          found = registry.find(options[:agent])
          abort(found.failure.message) if found.failure?

          agent = found.value!
          unless Array(agent.credential_scopes).include?(scope.to_s)
            abort("scope #{scope} not in agent credential_scopes")
          end

          broker = if options[:dry_run]
                     Atlas::Tools::CredentialBrokers::DenyAllBroker.new
                   else
                     Atlas::Tools::CredentialBrokers::EnvBroker.new(allowed_scopes: agent.credential_scopes)
                   end
          digest = Digest::SHA256.hexdigest("#{options[:agent]}:#{scope}:#{Time.now.to_i}")
          result = broker.mint(scope: scope, action_digest: digest, agent_id: agent.id)
          puts JSON.pretty_generate(result)
        end
      end

      class Cron < Thor
        desc "start", "Start workflow cron scheduler tick loop"
        option :profile, aliases: "-p", type: :string
        option :tick, type: :numeric, default: 60, desc: "Tick interval seconds"
        def start
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          run_workflow = Atlas::Supervisor::RunWorkflow.new(db)
          scheduler = Atlas::Supervisor::CronScheduler.new(db: db, run_workflow: run_workflow)
          puts "Cron scheduler started (tick=#{options[:tick]}s). Ctrl+C to stop."
          scheduler.start(tick_seconds: options[:tick])
        end
      end
    end
  end
end

require "json"
