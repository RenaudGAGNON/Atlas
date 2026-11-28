# frozen_string_literal: true

module Atlas
  module Memory
    module Provenance
      TRUST_LEVELS = %w[trusted normal untrusted].freeze
      SOURCES = %w[
        user agent tool network session reflect auto failure_pipeline pin admin
      ].freeze
      AUTO_BLOCKED_TRUST = %w[untrusted].freeze
      AUTO_BLOCKED_SOURCES = %w[network].freeze

      module_function

      def normalize(raw)
        hash = case raw
               when Hash then raw.transform_keys(&:to_s)
               else {}
               end
        trust = hash["trust"].to_s
        trust = "trusted" if trust.empty?
        source = hash["source"].to_s
        source = "agent" if source.empty?

        unless TRUST_LEVELS.include?(trust)
          raise Atlas::Types::ValidationError, "invalid provenance.trust: #{trust}"
        end
        unless SOURCES.include?(source)
          # soft: allow unknown sources but flag
          hash["source_unvalidated"] = source
        end

        hash.merge("trust" => trust, "source" => source.empty? ? "agent" : source)
      end

      def soft_normalize(raw)
        normalize(raw)
      rescue Atlas::Types::ValidationError
        hash = raw.is_a?(Hash) ? raw.transform_keys(&:to_s) : {}
        hash.merge("trust" => "untrusted", "source" => hash["source"].to_s.empty? ? "agent" : hash["source"].to_s)
      end

      def auto_recall_allowed?(record)
        provenance = record[:provenance] || record["provenance"] || {}
        provenance = provenance.transform_keys(&:to_s) if provenance.is_a?(Hash)
        return false unless provenance.is_a?(Hash)

        trust = provenance["trust"].to_s
        source = provenance["source"].to_s
        return false if AUTO_BLOCKED_TRUST.include?(trust)
        return false if AUTO_BLOCKED_SOURCES.include?(source)
        return false if provenance["protected"] == true || provenance["session_protected"] == true
        return false if provenance["protected"].to_s == "true" || provenance["session_protected"].to_s == "true"

        true
      end

      def exclusion_reason(record)
        return nil if auto_recall_allowed?(record)

        provenance = record[:provenance] || record["provenance"] || {}
        provenance = provenance.transform_keys(&:to_s) if provenance.is_a?(Hash)
        trust = provenance["trust"].to_s
        source = provenance["source"].to_s
        return "trust:#{trust}" if AUTO_BLOCKED_TRUST.include?(trust)
        return "source:#{source}" if AUTO_BLOCKED_SOURCES.include?(source)
        return "session_protected" if provenance["session_protected"]

        "protected"
      end
    end
  end
end
