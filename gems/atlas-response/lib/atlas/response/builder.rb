# frozen_string_literal: true

module Atlas
  module Response
    class Builder
      def initialize
        @parts = []
        @code = Codes::SUCCESS
        @details = {}
      end

      def text(content)
        @parts << { type: :text, content: content.to_s }
      end

      def web_view(html)
        @parts << { type: :web_view, content: html.to_s }
      end

      def code(value, details: {})
        @code = Codes::ALL.include?(value) ? value : value.to_sym
        @details = details
      end

      def to_response
        ResponseObject.new(parts: @parts, code: @code, details: @details)
      end
    end
  end
end
