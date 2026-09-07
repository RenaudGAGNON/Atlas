# frozen_string_literal: true

require "yaml"

module Atlas
  module Tools
    # Observes authorized-but-dangerous chains (EPIC-55). Shadow by default.
    class TaintTracker
      Decision = Data.define(:decision, :reason, :enforce, :patterns)

      DEFAULT_PATTERNS = [
        { id: "clone_exec", match: [/git\s+clone/i, %r{\./|bash |sh |make |bundle |npm |pip }], window: 5 },
        { id: "curl_exec", match: [/curl\s+/i, /\|\s*(ba)?sh/i], window: 3 }
      ].freeze

      def initialize(config: nil, shadow: nil, audit: nil)
        @config = config || load_config
        @shadow = shadow.nil? ? ENV.fetch("ATLAS_TAINT_SHADOW", "1") != "0" : shadow
        @audit = audit || ->(_ev) {}
        @history = []
        @patterns = Array(@config["patterns"]).empty? ? DEFAULT_PATTERNS : normalize_patterns(@config["patterns"])
      end

      def observe(tool:, params:, context: nil)
        entry = { tool: tool.to_s, params: params.to_h, at: Time.now.to_f, provenance: provenance(context) }
        @history << entry
        @history.shift if @history.size > 50

        hit = matching_pattern
        if hit
          decision = (@config["on_match"] || "require_approval").to_sym
          decision = :deny if decision.to_s == "deny"
          event = {
            type: "taint.behavior",
            pattern: hit[:id],
            decision: decision,
            shadow: @shadow,
            provenance: entry[:provenance]
          }
          @audit.call(event)
          return {
            enforce: !@shadow,
            decision: @shadow ? :allow : decision,
            reason: "behavior pattern #{hit[:id]}",
            patterns: [hit[:id]]
          }
        end

        { enforce: false, decision: :allow, reason: nil, patterns: [] }
      end

      private

      def provenance(context)
        return "trusted" unless context

        if context.respond_to?(:subagent_depth) && context.subagent_depth.to_i.positive?
          "untrusted"
        elsif context.respond_to?(:security_profile) && context.security_profile
          context.security_profile.trust
        else
          "trusted"
        end
      end

      def matching_pattern
        @patterns.each do |pattern|
          window = @history.last(Integer(pattern[:window] || 5))
          texts = window.map { |e| e[:params].values.join(" ") }
          matched = Array(pattern[:match]).all? do |rx|
            texts.any? { |t| t.match?(rx) }
          end
          return pattern if matched
        end
        nil
      end

      def normalize_patterns(raw)
        raw.map do |p|
          {
            id: p["id"] || p[:id],
            match: Array(p["match"] || p[:match]).map { |s| Regexp.new(s.to_s, Regexp::IGNORECASE) },
            window: p["window"] || p[:window] || 5
          }
        end
      end

      def load_config
        path = ENV.fetch("ATLAS_TAINT_CONFIG", nil)
        path = File.expand_path("../../../../../config/taint.yml", __dir__) if path.to_s.empty?
        return {} unless File.file?(path)

        YAML.safe_load_file(path) || {}
      rescue StandardError
        {}
      end
    end
  end
end
