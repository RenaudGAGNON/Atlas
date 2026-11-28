# frozen_string_literal: true

module Atlas
  module Memory
    module RetentionScore
      module_function

      def call(record, policy: RetentionPolicy.load, now: Time.now.utc)
        access = (record[:access_count] || record["access_count"] || 0).to_i
        importance = (record[:importance_score] || record["importance_score"] || 0.5).to_f
        last = record[:last_accessed_at] || record["last_accessed_at"] ||
               record[:updated_at] || record["updated_at"] || now
        days = ((now - coerce_time(last)) / 86_400.0).clamp(0.0, 10_000.0)
        lambda = policy.decay_lambda
        importance * Math.exp(-lambda * days) * (1.0 + (0.1 * Math.log(1.0 + access)))
      end

      def coerce_time(value)
        case value
        when Time then value
        when DateTime then value.to_time
        else Time.parse(value.to_s)
        end
      rescue StandardError
        Time.now.utc
      end
    end
  end
end
