# frozen_string_literal: true

require "time"

module Atlas
  module Supervisor
    # Parses and evaluates schedule kinds: cron | at | every.
    class ScheduleExpr
      DURATION = /\A(\d+)(s|m|h|d)\z/i
      CRON_FIELDS = /\A\S+(?:\s+\S+){4}\z/

      def self.infer_kind(expr, every: false)
        return "every" if every
        return "cron" if expr.to_s.strip.match?(CRON_FIELDS)
        return "at" if duration?(expr) || iso8601?(expr)

        raise ArgumentError, "cannot infer schedule kind from #{expr.inspect} (use --cron/--at/--every)"
      end

      def self.duration?(expr)
        expr.to_s.strip.match?(DURATION)
      end

      def self.iso8601?(expr)
        Time.iso8601(expr.to_s.strip)
        true
      rescue ArgumentError
        false
      end

      def self.parse_duration(expr)
        m = expr.to_s.strip.match(DURATION)
        raise ArgumentError, "invalid duration #{expr.inspect} (expected e.g. 20m, 1h, 1d)" unless m

        n = m[1].to_i
        case m[2].downcase
        when "s" then n
        when "m" then n * 60
        when "h" then n * 3600
        when "d" then n * 86_400
        end
      end

      def initialize(kind:, expr:)
        @kind = kind.to_s
        @expr = expr.to_s.strip
        validate!
      end

      attr_reader :kind, :expr

      def due?(now:, last_run_at: nil, created_at: nil)
        case @kind
        when "cron"
          CronParser.due?(@expr, time: now)
        when "at"
          at_due?(now: now, last_run_at: last_run_at)
        when "every"
          every_due?(now: now, last_run_at: last_run_at, created_at: created_at)
        else
          false
        end
      end

      def next_run_at(now: Time.now.utc, last_run_at: nil, created_at: nil)
        case @kind
        when "at"
          return nil if last_run_at

          at_time
        when "every"
          base = last_run_at || created_at || now
          base_time = coerce_time(base) || now
          base_time + parse_duration(@expr)
        when "cron"
          # Approximate: next minute boundary; CronScheduler uses tick + due?
          now + 60
        end
      end

      def one_shot?
        @kind == "at"
      end

      private

      def validate!
        case @kind
        when "cron"
          CronParser.new(@expr)
        when "at"
          if self.class.duration?(@expr)
            parse_duration(@expr)
          else
            Time.iso8601(@expr)
          end
        when "every"
          parse_duration(@expr)
        else
          raise ArgumentError, "unknown schedule kind #{@kind.inspect}"
        end
      end

      def parse_duration(expr)
        self.class.parse_duration(expr)
      end

      def at_time
        if self.class.duration?(@expr)
          # Relative at is resolved at insert time into absolute ISO; if still relative, treat as from now.
          Time.now.utc + parse_duration(@expr)
        else
          Time.iso8601(@expr).utc
        end
      end

      def at_due?(now:, last_run_at:)
        return false if last_run_at

        coerce_time(at_time) <= now
      end

      def every_due?(now:, last_run_at:, created_at:)
        interval = parse_duration(@expr)
        base = last_run_at || created_at
        return true if base.nil?

        (now - coerce_time(base)) >= interval
      end

      def coerce_time(value)
        return nil if value.nil?
        return value.utc if value.respond_to?(:utc)
        return value.to_time.utc if value.respond_to?(:to_time)

        Time.parse(value.to_s).utc
      end
    end
  end
end
