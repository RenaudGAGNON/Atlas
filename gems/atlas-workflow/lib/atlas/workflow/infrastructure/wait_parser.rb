# frozen_string_literal: true

module Atlas
  module Workflow
    module WaitParser
      UNITS = {
        "s" => 1,
        "sec" => 1,
        "secs" => 1,
        "second" => 1,
        "seconds" => 1,
        "m" => 60,
        "min" => 60,
        "mins" => 60,
        "minute" => 60,
        "minutes" => 60,
        "h" => 3_600,
        "hr" => 3_600,
        "hrs" => 3_600,
        "hour" => 3_600,
        "hours" => 3_600,
        "d" => 86_400,
        "day" => 86_400,
        "days" => 86_400
      }.freeze

      module_function

      def seconds(value)
        raw = value.to_s.strip
        return 0 if raw.empty?

        match = raw.match(/\A(\d+(?:\.\d+)?)\s*([a-z]+)?\z/i)
        raise Atlas::Types::ValidationError, "invalid wait duration: #{value.inspect}" unless match

        amount = match[1].to_f
        unit = (match[2] || "s").downcase
        multiplier = UNITS[unit]
        raise Atlas::Types::ValidationError, "unknown wait unit: #{unit}" unless multiplier

        (amount * multiplier).to_i
      end

      def honor?
        ENV["ATLAS_HONOR_WAIT"].to_s == "1"
      end
    end
  end
end
