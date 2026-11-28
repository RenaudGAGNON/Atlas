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
        desc "start", "Start cron scheduler (workflows + scheduled jobs)"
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

        desc "add SCHEDULE MESSAGE", "Schedule a task (cron expr, duration like 20m, or ISO8601)"
        option :profile, aliases: "-p", type: :string
        option :name, type: :string, desc: "Job name"
        option :cron, type: :string, desc: "5-field cron expression"
        option :at, type: :string, desc: "One-shot: ISO8601 or relative duration (20m)"
        option :every, type: :string, desc: "Interval duration (e.g. 1h)"
        option :workflow, type: :string, desc: "Workflow YAML path (instead of agent message)"
        option :agent, type: :string, default: "developer", desc: "Agent role for message jobs"
        option :team, type: :string, desc: "Team id for agent jobs"
        def add(schedule = nil, message = nil)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          store = Atlas::Supervisor::ScheduledJobStore.new(db: db)

          kind, expr = resolve_schedule(schedule)
          payload_kind, payload = resolve_payload(message)
          name = options[:name].to_s
          name = default_job_name(payload_kind, payload) if name.empty?

          job = store.add!(
            name: name,
            schedule_kind: kind,
            schedule_expr: expr,
            payload_kind: payload_kind,
            payload: payload
          )
          puts JSON.pretty_generate(job)
        end

        desc "list", "List scheduled jobs"
        option :profile, aliases: "-p", type: :string
        option :json, type: :boolean, default: false
        def list
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          jobs = Atlas::Supervisor::ScheduledJobStore.new(db: db).list
          if options[:json]
            puts JSON.pretty_generate(jobs)
          elsif jobs.empty?
            puts "(no scheduled jobs)"
          else
            jobs.each do |j|
              puts "#{j[:id]}  #{j[:name]}  #{j[:schedule_kind]}=#{j[:schedule_expr]}  " \
                   "enabled=#{j[:enabled]}  phase=#{j[:phase]}  next=#{j[:next_run_at]}"
            end
          end
        end

        desc "enable ID", "Enable a scheduled job"
        option :profile, aliases: "-p", type: :string
        def enable(id)
          ok = job_store.enable!(id)
          abort("job not found: #{id}") unless ok
          puts "enabled #{id}"
        end

        desc "disable ID", "Disable a scheduled job"
        option :profile, aliases: "-p", type: :string
        def disable(id)
          ok = job_store.disable!(id)
          abort("job not found: #{id}") unless ok
          puts "disabled #{id}"
        end

        desc "rm ID", "Remove a scheduled job"
        option :profile, aliases: "-p", type: :string
        def rm(id)
          ok = job_store.remove!(id)
          abort("job not found: #{id}") unless ok
          puts "removed #{id}"
        end

        desc "fire ID", "Run a scheduled job now"
        option :profile, aliases: "-p", type: :string
        def fire(id)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          run_workflow = Atlas::Supervisor::RunWorkflow.new(db)
          scheduler = Atlas::Supervisor::CronScheduler.new(db: db, run_workflow: run_workflow)
          result = scheduler.run_job!(id)
          abort("run failed for #{id}") if result.nil?
          puts "ran #{id}"
        end

        desc "status", "Show workflow cron runs + scheduled jobs"
        option :profile, aliases: "-p", type: :string
        def status
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          scheduler = Atlas::Supervisor::CronScheduler.new(db: db, run_workflow: ->(**_) {})
          scheduler.send(:migrate_cron_runs!)
          puts "## workflow cron_runs"
          if db.table_exists?(:cron_runs) && db[:cron_runs].any?
            db[:cron_runs].each do |row|
              puts "#{row[:path]} phase=#{row[:phase]} failures=#{row[:failure_count]} disabled=#{row[:disabled]} fired=#{row[:fired_at]}"
            end
          else
            puts "(none)"
          end
          puts "## scheduled_jobs"
          jobs = scheduler.job_store.list
          if jobs.empty?
            puts "(none)"
          else
            jobs.each do |j|
              puts "#{j[:id]} #{j[:name]} #{j[:schedule_kind]}=#{j[:schedule_expr]} enabled=#{j[:enabled]} phase=#{j[:phase]}"
            end
          end
        end

        desc "missed", "Recover missed cron jobs once"
        option :profile, aliases: "-p", type: :string
        def missed
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          run_workflow = Atlas::Supervisor::RunWorkflow.new(db)
          scheduler = Atlas::Supervisor::CronScheduler.new(db: db, run_workflow: run_workflow)
          recovered = scheduler.recover_missed!
          puts recovered.empty? ? "no missed jobs" : "recovered:\n#{recovered.map { |p| "  #{p}" }.join("\n")}"
        end

        no_commands do
          def job_store
            profile = options[:profile] || Profile.name
            db = Database.connect(profile: profile)
            Atlas::Supervisor::ScheduledJobStore.new(db: db)
          end

          def resolve_schedule(positional)
            if options[:every]
              ["every", options[:every]]
            elsif options[:at]
              ["at", options[:at]]
            elsif options[:cron]
              ["cron", options[:cron]]
            elsif positional
              kind = Atlas::Supervisor::ScheduleExpr.infer_kind(positional, every: false)
              [kind, positional]
            else
              abort("schedule required (positional, or --cron/--at/--every)")
            end
          end

          def resolve_payload(message)
            if options[:workflow]
              ["workflow", { "workflow_path" => options[:workflow] }]
            elsif message
              payload = { "message" => message, "agent" => options[:agent] || "developer" }
              payload["team"] = options[:team] if options[:team]
              ["agent", payload]
            else
              abort("provide MESSAGE or --workflow PATH")
            end
          end

          def default_job_name(payload_kind, payload)
            if payload_kind == "workflow"
              File.basename(payload["workflow_path"].to_s, ".*")
            else
              payload["message"].to_s[0, 40].gsub(/\s+/, "-")
            end
          end
        end
      end
    end
  end
end

require "json"
