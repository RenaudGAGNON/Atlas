# frozen_string_literal: true

module Atlas
  module Runtime
    # Inverse of profile redaction: restore first/last name tokens for human display.
    # Secrets / unlabeled PII stay redacted (no reversible mapping).
    class RevealMessages
      def initialize(reveal_map:)
        @reveal_map = Array(reveal_map)
          .to_h
          .transform_keys(&:to_s)
          .transform_values(&:to_s)
          .reject { |token, value| token.empty? || value.empty? }
          .sort_by { |token, _| -token.length }
      end

      def call(messages:)
        Array(messages).map { |msg| reveal_message(msg) }
      end

      def reveal_text(text)
        out = text.to_s
        @reveal_map.each do |token, value|
          out = out.gsub(token, value)
        end
        out
      end

      private

      def reveal_message(msg)
        return msg unless msg.is_a?(Hash)

        content = msg[:content] || msg["content"]
        return msg if content.nil?

        revealed = case content
                   when String then reveal_text(content)
                   when Hash then reveal_nested(content)
                   when Array then content.map { |part| reveal_content_part(part) }
                   else content
                   end

        if msg.key?(:content)
          msg.merge(content: revealed)
        else
          msg.merge("content" => revealed)
        end
      end

      def reveal_content_part(part)
        return reveal_nested(part) if part.is_a?(Hash)
        return reveal_text(part) if part.is_a?(String)

        part
      end

      def reveal_nested(value)
        case value
        when Hash
          value.to_h.transform_values { |v| reveal_nested(v) }
        when Array
          value.map { |v| reveal_nested(v) }
        when String
          reveal_text(value)
        else
          value
        end
      end
    end
  end
end
