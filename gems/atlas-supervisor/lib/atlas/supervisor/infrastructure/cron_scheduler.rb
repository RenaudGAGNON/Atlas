# frozen_string_literal: true

require "yaml"
require "digest/sha2"

module Atlas
  module Supervisor
    class CronScheduler
      CRON_PATTERN = /cron\s+"([^"]+)"/
      WEEKLY_COOLDOWN = 6.5 * 86_400
      DEFAULT_COOLDOWN = 14 * 60

      def initialize(db:, run_workflow:, scan_paths: nil)
        @db = db
        @run_workflow = run_workflow
        @scan_paths = scan_paths || default_scan_paths
        @running = false
        migrate_cron_runs!
      end

      def start(tick_seconds: 60)
        @running = true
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
          next unless due?(entry)

          @run_workflow.call(workflow_path: entry[:path], inputs: {})
          mark_fired!(entry)
        rescue StandardError => e
          warn "[cron] #{entry[:path]} failed: #{e.message}"
        end
      end

      def cron_workflows
        @scan_paths.flat_map { |root| scan_root(root) }
      end

      private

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

      def due?(entry)
        row = @db[:cron_runs][id: cron_key(entry)]
        return true unless row

        cooldown = weekly?(entry[:cron]) ? WEEKLY_COOLDOWN : DEFAULT_COOLDOWN
        fired = row[:fired_at]
        fired_time = fired.respond_to?(:to_time) ? fired.to_time.utc : fired
        fired_time.nil? || (Time.now.utc - fired_time) >= cooldown
      end

      def mark_fired!(entry)
        key = cron_key(entry)
        now = Time.now.utc
        if @db[:cron_runs][id: key]
          @db[:cron_runs].where(id: key).update(fired_at: now, path: entry[:path])
        else
          @db[:cron_runs].insert(id: key, path: entry[:path], cron: entry[:cron], fired_at: now)
        end
      end

      def cron_key(entry)
        Digest::SHA256.hexdigest("#{entry[:path]}:#{entry[:cron]}")[0, 32]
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
        end
      end
    end
  end
end

require "async" if defined?(Async)
