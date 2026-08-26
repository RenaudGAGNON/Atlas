# frozen_string_literal: true

module Atlas
  module Runtime
    class RedactMessages
      def initialize(rules:, default_replacement: "[REDACTED:{id}]")
        @rules = Array(rules).select(&:enabled)
        @default_replacement = default_replacement.to_s
      end

      def call(messages:)
        Array(messages).map { |msg| redact_message(msg) }
      end

      def redact_text(text)
        out = text.to_s
        @rules.each do |rule|
          re = rule.regexp
          next unless re

          replacement = format_replacement(rule)
          out = out.gsub(re, replacement)
        end
        out
      end

      # Redact string leaves inside an arbitrary payload (EPIC-45 session log).
      def redact_payload(payload)
        redact_nested(payload)
      end

      private

      def redact_message(msg)
        return msg unless msg.is_a?(Hash)

        content = msg[:content] || msg["content"]
        return msg if content.nil?

        redacted = case content
                   when String then redact_text(content)
                   when Hash then redact_nested(content)
                   when Array then content.map { |part| redact_content_part(part) }
                   else content
                   end

        if msg.key?(:content)
          msg.merge(content: redacted)
        else
          msg.merge("content" => redacted)
        end
      end

      def redact_content_part(part)
        return redact_nested(part) if part.is_a?(Hash)
        return redact_text(part) if part.is_a?(String)

        part
      end

      def redact_nested(value)
        case value
        when Hash
          value.to_h.transform_values { |v| redact_nested(v) }
        when Array
          value.map { |v| redact_nested(v) }
        when String
          redact_text(value)
        else
          value
        end
      end

      def format_replacement(rule)
        raw = (rule.replacement || @default_replacement).to_s
        raw
          .gsub("{id}", rule.id.to_s)
          .gsub("{category}", rule.category.to_s)
          .gsub("{label}", rule.label.to_s)
      end
    end
  end
end
