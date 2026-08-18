# frozen_string_literal: true

module Atlas
  module Response
    class ResponseObject
      attr_reader :parts, :code, :details

      def initialize(parts:, code:, details:)
        @parts = parts.freeze
        @code = code
        @details = details.freeze
      end

      def kind
        return :web_view if parts.any? { |part| part[:type] == :web_view }

        :text
      end

      def text_content
        parts.select { |p| p[:type] == :text }.map { |p| p[:content] }.join("\n")
      end

      def web_view_html
        parts.select { |part| part[:type] == :web_view }.map { |part| part[:content] }.join("\n")
      end

      def to_h
        {
          code: code,
          details: details,
          parts: parts
        }
      end

      def as_json(*)
        to_h.transform_keys(&:to_s).tap do |h|
          h["code"] = code.to_s
        end
      end

      def to_json(*)
        as_json.to_json(*)
      end
    end
  end
end
