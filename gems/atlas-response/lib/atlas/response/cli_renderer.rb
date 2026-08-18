# frozen_string_literal: true

module Atlas
  module Response
    class CLIRenderer
      def render(response)
        lines = []
        lines << response.text_content unless response.text_content.empty?
        lines << "[#{response.code}]"
        lines << format_details(response.details) unless response.details.empty?
        lines.compact.join("\n")
      end

      private

      def format_details(details)
        details.map { |k, v| "  #{k}: #{v}" }.join("\n")
      end
    end
  end
end
