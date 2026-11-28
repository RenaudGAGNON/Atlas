# frozen_string_literal: true

require "yaml"

module Atlas
  module Memory
    class RetentionPolicy
      STATUSES = %w[active archived forgotten].freeze

      DEFAULTS = {
        "cold_ttl_days" => 180,
        "cold_min_idle_days" => 90,
        "cold_max_access_count" => 1,
        "conversation_ttl_days" => 30,
        "protected_access_threshold" => 3,
        "decay_lambda" => 0.01,
        "min_recall_score" => 0.05
      }.freeze

      attr_reader :defaults, :scopes

      def self.load(path: nil)
        root = path || File.expand_path("../../../../../../config/memory_retention.yml", __dir__)
        root = File.expand_path("config/memory_retention.yml", Dir.pwd) unless File.file?(root)
        data = File.file?(root) ? YAML.safe_load_file(root) : {}
        new(data || {})
      rescue StandardError
        new({})
      end

      def initialize(config = {})
        raw = config.transform_keys(&:to_s)
        @defaults = DEFAULTS.merge((raw["defaults"] || {}).transform_keys(&:to_s))
        apply_env_overrides!
        @scopes = (raw["scopes"] || {}).transform_keys(&:to_s).transform_values do |v|
          (v || {}).transform_keys(&:to_s)
        end
      end

      def cold_ttl_days(scope = nil)
        scope_override(scope, "cold_ttl_days") || @defaults["cold_ttl_days"].to_i
      end

      def conversation_ttl_days
        @defaults["conversation_ttl_days"].to_i
      end

      def cold_min_idle_days
        @defaults["cold_min_idle_days"].to_i
      end

      def cold_max_access_count
        @defaults["cold_max_access_count"].to_i
      end

      def protected_access_threshold
        @defaults["protected_access_threshold"].to_i
      end

      def decay_lambda
        @defaults["decay_lambda"].to_f
      end

      def min_recall_score
        @defaults["min_recall_score"].to_f
      end

      def protected?(record)
        kind = (record[:kind] || record["kind"]).to_s
        scope = (record[:scope] || record["scope"]).to_s
        cognitive = (record[:cognitive_type] || record["cognitive_type"]).to_s
        access = (record[:access_count] || record["access_count"] || 0).to_i
        provenance = provenance_of(record)

        return true if kind == "procedure"
        return true if truthy?(provenance["pin"])
        return true if cognitive == "procedural" && provenance["source"].to_s == "failure_pipeline"
        return true if scope == "global" && kind == "preference"
        return true if access >= protected_access_threshold

        false
      end

      def initial_importance(provenance)
        p = (provenance || {}).transform_keys(&:to_s)
        return 1.0 if truthy?(p["pin"])
        return 0.9 if p["source"].to_s == "failure_pipeline"
        return 0.5 if p["source"].to_s == "auto"

        0.5
      end

      def expires_at_for(record, now: Time.now.utc)
        return nil if protected?(record)

        scope = (record[:scope] || record["scope"]).to_s
        if scope == "conversation"
          return now + (conversation_ttl_days * 86_400)
        end

        now + (cold_ttl_days(scope) * 86_400)
      end

      def cold_candidate?(record, now: Time.now.utc)
        return false if protected?(record)

        status = (record[:status] || record["status"] || "active").to_s
        return false unless status == "active"

        access = (record[:access_count] || record["access_count"] || 0).to_i
        last = record[:last_accessed_at] || record["last_accessed_at"] ||
               record[:updated_at] || record["updated_at"]
        updated = record[:updated_at] || record["updated_at"] || last
        return false if access > cold_max_access_count
        return false unless last && updated

        idle_days = ((now - time_of(last)) / 86_400.0)
        updated_days = ((now - time_of(updated)) / 86_400.0)
        idle_days > cold_min_idle_days && updated_days > cold_min_idle_days
      end

      private

      def apply_env_overrides!
        ttl = ENV["ATLAS_MEMORY_TTL_DAYS"].to_s.strip
        @defaults["cold_ttl_days"] = ttl.to_i if ttl.match?(/\A\d+\z/)
      end

      def scope_override(scope, key)
        return nil if scope.nil?

        cfg = @scopes[scope.to_s]
        return nil unless cfg

        cfg[key]
      end

      def provenance_of(record)
        raw = record[:provenance] || record["provenance"] || {}
        raw.is_a?(Hash) ? raw.transform_keys(&:to_s) : {}
      end

      def truthy?(value)
        value == true || value.to_s == "true"
      end

      def time_of(value)
        case value
        when Time then value
        when DateTime then value.to_time
        else Time.parse(value.to_s)
        end
      end
    end
  end
end
