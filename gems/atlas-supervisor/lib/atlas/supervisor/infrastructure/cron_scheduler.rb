# frozen_string_literal: true

require "yaml"
require "digest/sha2"
require "securerandom"

module Atlas
  module Supervisor
    class CronScheduler
      CRON_PATTERN = /cron\s+"([^"]+)"/
      WEEKLY_COOLDOWN = 6.5 * 86_400
      DEFAULT_COOLDOWN = 14 * 60
      DISABLE_AFTER_FAILURES = 10

      def initialize(db:, run_workflow:, scan_paths: nil, missed_policy: :run_once, run_agent: nil, job_store: nil)
        @db = db
        @run_workflow = run_workflow
        @run_agent = run_agent
        @scan_paths = scan_paths || default_scan_paths
        @missed_policy = missed_policy.to_sym
        @job_store = job_store || ScheduledJobStore.new(db: db)
        @running = false
        migrate_cron_runs!
      end

      attr_reader :job_store

      def start(tick_seconds: 60)
        @running = true
        recover_missed!
        Atlas::Runtime::Reactor.run do
          Async do
            loop do
              break unless @running

              tick
              sleep tick_seconds
            end
          end
        end
      end

      def stop!
        @running = false
      end

      def tick
        cron_workflows.each do |entry|
          next if disabled?(entry)
          next unless due?(entry)

          run_entry!(entry, phase: "scheduled")
        end
        tick_scheduled_jobs!
      end

      # Catch-up after downtime (EPIC-60).
      def recover_missed!(now: Time.now.utc)
        return [] if @missed_policy == :skip

        recovered = []
        cron_workflows.each do |entry|
          next if disabled?(entry)
          next unless overdue?(entry, now: now)

          run_entry!(entry, phase: "missed_recovery")
          recovered << entry[:path]
          break if @missed_policy == :run_once && recovered.any?
        end
        recovered.concat(tick_scheduled_jobs!(now: now))
        recovered
      end

      def cron_workflows
        @scan_paths.flat_map { |root| scan_root(root) }
      end

      def enable!(path)
        key = key_for_path(path)
        row = @db[:cron_runs][id: key]
        return false unless row

        @db[:cron_runs].where(id: key).update(disabled: false, failure_count: 0)
        true
      end

      def disable!(path, reason: "manual")
        key = key_for_path(path)
        row = @db[:cron_runs][id: key]
        return false unless row

        @db[:cron_runs].where(id: key).update(disabled: true, last_error: reason.to_s)
        true
      end

      def run_job!(job_or_id)
        job = job_or_id.is_a?(Hash) ? job_or_id : @job_store.get(job_or_id)
        raise ArgumentError, "scheduled job not found" unless job

        execute_scheduled_job!(job)
      end

      private

      def tick_scheduled_jobs!(now: Time.now.utc)
        fired = []
        @job_store.due_jobs(now: now).each do |job|
          execute_scheduled_job!(job, now: now)
          fired << job[:id]
        end
        fired
      end

      def execute_scheduled_job!(job, now: Time.now.utc)
        @job_store.mark_executing!(job[:id])
        case job[:payload_kind]
        when "workflow"
          path = job.dig(:payload, "workflow_path")
          @run_workflow.call(workflow_path: path, inputs: job.dig(:payload, "inputs") || {})
        when "agent"
          run_agent_job!(job)
        else
          raise ArgumentError, "unknown payload_kind #{job[:payload_kind]}"
        end
        @job_store.mark_completed!(job[:id], now: now)
        job[:id]
      rescue StandardError => e
        @job_store.mark_failed!(job[:id], e.message)
        warn "[cron] scheduled job #{job[:id]} failed: #{e.message}"
        nil
      end

      def run_agent_job!(job)
        if @run_agent
          @run_agent.call(job)
          return
        end

        boot = Atlas::Boot.for(surface: :cron, load_mcp: false)
        provider = Atlas::Runtime::ProviderFactory.build
        run_turn = Atlas::Runtime::RunTurn.new(
          llm_provider: provider,
          tool_registry: boot.registry
        )
        payload = job[:payload] || {}
        run_turn.call(
          session_id: "cron-#{job[:id]}-#{SecureRandom.hex(4)}",
          user_message: payload["message"].to_s,
          system_role: payload["agent"] || "developer",
          team: payload["team"]
        )
      end

      def default_scan_paths
        [File.expand_path("../../../../examples/workflows", __dir__)]
      end

      def scan_root(root)
        return [] unless Dir.exist?(root)

        Dir.glob(File.join(root, "**/*.yml")).filter_map do |path|
          doc = YAML.safe_load_file(path) || {}
          trigger = doc.dig("workflow", "trigger") || doc["trigger"]
          next unless trigger.is_a?(String)

          match = trigger.match(CRON_PATTERN)
          next unless match

          { path: path, cron: match[1], trigger: trigger }
        end
      end

      def run_entry!(entry, phase:)
        mark_phase!(entry, phase: "executing")
        @run_workflow.call(workflow_path: entry[:path], inputs: {})
        mark_fired!(entry, phase: "completed")
      rescue StandardError => e
        record_failure!(entry, e.message)
        warn "[cron] #{entry[:path]} failed: #{e.message}"
      end

      def due?(entry)
        overdue?(entry)
      end

      def overdue?(entry, now: Time.now.utc)
        row = @db[:cron_runs][id: cron_key(entry)]
        return true unless row

        fired = row[:fired_at]
        fired_time = fired.respond_to?(:to_time) ? fired.to_time.utc : fired
        return true if fired_time.nil?
        return false if (now - fired_time) < 60

        cron_matches = begin
          CronParser.due?(entry[:cron], time: now)
        rescue ArgumentError
          false
        end
        return true if cron_matches

        cooldown = weekly?(entry[:cron]) ? WEEKLY_COOLDOWN : DEFAULT_COOLDOWN
        (now - fired_time) >= cooldown
      end

      def disabled?(entry)
        row = @db[:cron_runs][id: cron_key(entry)]
        return false unless row

        row[:disabled] == true || row[:disabled] == 1
      end

      def mark_fired!(entry, phase: "completed")
        key = cron_key(entry)
        now = Time.now.utc
        if @db[:cron_runs][id: key]
          @db[:cron_runs].where(id: key).update(
            fired_at: now,
            path: entry[:path],
            phase: phase,
            failure_count: 0,
            last_error: nil
          )
        else
          @db[:cron_runs].insert(
            id: key, path: entry[:path], cron: entry[:cron], fired_at: now,
            phase: phase, failure_count: 0, disabled: false, last_error: nil
          )
        end
      end

      def mark_phase!(entry, phase:)
        key = cron_key(entry)
        row = @db[:cron_runs][id: key]
        if row
          @db[:cron_runs].where(id: key).update(phase: phase)
        else
          @db[:cron_runs].insert(
            id: key, path: entry[:path], cron: entry[:cron], fired_at: Time.at(0).utc,
            phase: phase, failure_count: 0, disabled: false, last_error: nil
          )
        end
      end

      def record_failure!(entry, message)
        key = cron_key(entry)
        row = @db[:cron_runs][id: key]
        count = row ? row[:failure_count].to_i + 1 : 1
        disabled = count >= DISABLE_AFTER_FAILURES
        if row
          @db[:cron_runs].where(id: key).update(
            phase: "failed",
            failure_count: count,
            last_error: message.to_s[0, 500],
            disabled: disabled
          )
        else
          @db[:cron_runs].insert(
            id: key, path: entry[:path], cron: entry[:cron], fired_at: Time.at(0).utc,
            phase: "failed", failure_count: count, disabled: disabled, last_error: message.to_s[0, 500]
          )
        end
      end

      def cron_key(entry)
        Digest::SHA256.hexdigest("#{entry[:path]}:#{entry[:cron]}")[0, 32]
      end

      def key_for_path(path)
        entry = cron_workflows.find { |e| e[:path] == path }
        entry ? cron_key(entry) : Digest::SHA256.hexdigest("#{path}:")[0, 32]
      end

      def weekly?(cron_expr)
        parts = cron_expr.to_s.split(/\s+/)
        parts.length >= 5 && parts[4].match?(/\A[0-7]\z/)
      end

      def migrate_cron_runs!
        return unless @db

        @db.create_table?(:cron_runs) do
          String :id, primary_key: true, size: 32
          String :path, null: false, text: true
          String :cron, null: false
          DateTime :fired_at, null: false
          String :phase, null: true
          Integer :failure_count, null: false, default: 0
          TrueClass :disabled, null: false, default: false
          String :last_error, null: true, text: true
        end

        cols = @db.schema(:cron_runs).map(&:first)
        @db.alter_table(:cron_runs) do
          add_column :phase, String, null: true unless cols.include?(:phase)
          add_column :failure_count, Integer, null: false, default: 0 unless cols.include?(:failure_count)
          add_column :disabled, TrueClass, null: false, default: false unless cols.include?(:disabled)
          add_column :last_error, String, null: true, text: true unless cols.include?(:last_error)
        end
      end
    end
  end
end

require "async" if defined?(Async)
