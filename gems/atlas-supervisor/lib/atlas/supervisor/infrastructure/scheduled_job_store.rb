# frozen_string_literal: true

require "json"
require "securerandom"

module Atlas
  module Supervisor
    # Persisted agent/workflow jobs for CronScheduler (cron | at | every).
    class ScheduledJobStore
      DISABLE_AFTER_FAILURES = 10

      def initialize(db:)
        @db = db
        migrate!
      end

      def add!(
        name:,
        schedule_kind:,
        schedule_expr:,
        payload_kind:,
        payload:,
        enabled: true
      )
        kind = schedule_kind.to_s
        expr = resolve_expr(kind, schedule_expr)
        schedule = ScheduleExpr.new(kind: kind, expr: expr)
        payload_h = stringify_keys(payload)
        validate_payload!(payload_kind, payload_h)

        now = Time.now.utc
        id = SecureRandom.uuid
        next_at = schedule.next_run_at(now: now, created_at: now)
        row = {
          id: id,
          name: name.to_s,
          schedule_kind: kind,
          schedule_expr: expr,
          payload_kind: payload_kind.to_s,
          payload_json: JSON.generate(payload_h),
          enabled: enabled ? true : false,
          next_run_at: next_at,
          last_run_at: nil,
          phase: "scheduled",
          failure_count: 0,
          last_error: nil,
          created_at: now,
          updated_at: now
        }
        @db[:scheduled_jobs].insert(row)
        get(id)
      end

      def get(id)
        row = @db[:scheduled_jobs][id: id.to_s]
        row && hydrate(row)
      end

      def list(enabled_only: false)
        ds = @db[:scheduled_jobs].order(:created_at)
        ds = ds.where(enabled: true) if enabled_only
        ds.all.map { |r| hydrate(r) }
      end

      def enable!(id)
        update_flags!(id, enabled: true, failure_count: 0, last_error: nil)
      end

      def disable!(id, reason: "manual")
        update_flags!(id, enabled: false, last_error: reason.to_s)
      end

      def remove!(id)
        @db[:scheduled_jobs].where(id: id.to_s).delete.positive?
      end

      def due_jobs(now: Time.now.utc)
        list(enabled_only: true).select { |job| due?(job, now: now) }
      end

      def due?(job, now: Time.now.utc)
        return false unless job[:enabled]

        schedule = ScheduleExpr.new(kind: job[:schedule_kind], expr: job[:schedule_expr])
        schedule.due?(now: now, last_run_at: job[:last_run_at], created_at: job[:created_at])
      end

      def mark_executing!(id)
        @db[:scheduled_jobs].where(id: id.to_s).update(phase: "executing", updated_at: Time.now.utc)
      end

      def mark_completed!(id, now: Time.now.utc)
        job = get(id)
        return unless job

        schedule = ScheduleExpr.new(kind: job[:schedule_kind], expr: job[:schedule_expr])
        attrs = {
          phase: "completed",
          last_run_at: now,
          failure_count: 0,
          last_error: nil,
          updated_at: now,
          next_run_at: schedule.next_run_at(now: now, last_run_at: now, created_at: job[:created_at])
        }
        if schedule.one_shot?
          attrs[:enabled] = false
          attrs[:phase] = "done"
          attrs[:next_run_at] = nil
        end
        @db[:scheduled_jobs].where(id: id.to_s).update(attrs)
      end

      def mark_failed!(id, message)
        job = get(id)
        return unless job

        count = job[:failure_count].to_i + 1
        disabled = count >= DISABLE_AFTER_FAILURES
        @db[:scheduled_jobs].where(id: id.to_s).update(
          phase: "failed",
          failure_count: count,
          last_error: message.to_s[0, 500],
          enabled: disabled ? false : job[:enabled],
          updated_at: Time.now.utc
        )
      end

      private

      def resolve_expr(kind, expr)
        raw = expr.to_s.strip
        if kind == "at" && ScheduleExpr.duration?(raw)
          (Time.now.utc + ScheduleExpr.parse_duration(raw)).iso8601
        else
          raw
        end
      end

      def validate_payload!(kind, payload)
        case kind.to_s
        when "workflow"
          raise ArgumentError, "payload.workflow_path required" if payload["workflow_path"].to_s.empty?
        when "agent"
          raise ArgumentError, "payload.message required" if payload["message"].to_s.empty?
        else
          raise ArgumentError, "payload_kind must be workflow or agent"
        end
      end

      def update_flags!(id, **attrs)
        n = @db[:scheduled_jobs].where(id: id.to_s).update(attrs.merge(updated_at: Time.now.utc))
        n.positive?
      end

      def hydrate(row)
        payload = begin
          JSON.parse(row[:payload_json].to_s)
        rescue JSON::ParserError
          {}
        end
        {
          id: row[:id],
          name: row[:name],
          schedule_kind: row[:schedule_kind],
          schedule_expr: row[:schedule_expr],
          payload_kind: row[:payload_kind],
          payload: payload,
          enabled: row[:enabled] == true || row[:enabled] == 1,
          next_run_at: row[:next_run_at],
          last_run_at: row[:last_run_at],
          phase: row[:phase],
          failure_count: row[:failure_count].to_i,
          last_error: row[:last_error],
          created_at: row[:created_at],
          updated_at: row[:updated_at]
        }
      end

      def stringify_keys(hash)
        hash.to_h.transform_keys(&:to_s)
      end

      def migrate!
        return unless @db

        @db.create_table?(:scheduled_jobs) do
          String :id, primary_key: true, size: 64
          String :name, null: false
          String :schedule_kind, null: false
          String :schedule_expr, null: false
          String :payload_kind, null: false
          String :payload_json, null: false, text: true
          TrueClass :enabled, null: false, default: true
          DateTime :next_run_at, null: true
          DateTime :last_run_at, null: true
          String :phase, null: true
          Integer :failure_count, null: false, default: 0
          String :last_error, null: true, text: true
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
        end
      end
    end
  end
end
