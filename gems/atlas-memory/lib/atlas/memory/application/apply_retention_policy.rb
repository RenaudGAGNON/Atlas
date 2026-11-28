# frozen_string_literal: true

module Atlas
  module Memory
    class ApplyRetentionPolicy
      def initialize(policy: RetentionPolicy.load)
        @policy = policy
      end

      def expires_at(record, now: Time.now.utc)
        @policy.expires_at_for(record, now: now)
      end

      def cold_candidates(records, now: Time.now.utc)
        Array(records).select { |r| @policy.cold_candidate?(r, now: now) }
      end

      def protected?(record)
        @policy.protected?(record)
      end
    end
  end
end
