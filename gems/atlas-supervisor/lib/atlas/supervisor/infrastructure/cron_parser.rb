# frozen_string_literal: true

module Atlas
  module Supervisor
    # Minimal 5-field cron matcher (min hour dom mon dow). Supports *, N, */N, lists, ranges.
    class CronParser
      def self.due?(expr, time: Time.now.utc)
        new(expr).due?(time)
      end

      def initialize(expr)
        @parts = expr.to_s.strip.split(/\s+/)
        raise ArgumentError, "cron needs 5 fields" unless @parts.length == 5
      end

      def due?(time)
        min, hour, dom, mon, dow = @parts
        match?(min, time.min) &&
          match?(hour, time.hour) &&
          match?(dom, time.day) &&
          match?(mon, time.month) &&
          match_dow?(dow, time.wday)
      end

      private

      def match?(field, value)
        field.to_s.split(",").any? do |token|
          if token == "*"
            true
          elsif token.start_with?("*/")
            step = token.delete_prefix("*/").to_i
            step.positive? && (value % step).zero?
          elsif token.include?("-")
            a, b = token.split("-", 2).map(&:to_i)
            value >= a && value <= b
          else
            token.to_i == value
          end
        end
      end

      def match_dow?(field, wday)
        field.to_s.split(",").any? do |token|
          if token == "*"
            true
          elsif token.start_with?("*/")
            step = token.delete_prefix("*/").to_i
            step.positive? && (wday % step).zero?
          else
            n = token.to_i
            n = 0 if n == 7
            n == wday
          end
        end
      end
    end
  end
end
