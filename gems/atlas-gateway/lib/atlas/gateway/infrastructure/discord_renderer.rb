# frozen_string_literal: true

module Atlas
  module Gateway
    class DiscordRenderer
      def render(response)
        text = response.text_content
        return text if text && !text.empty?

        code = response.code.to_s
        details = response.details
        lines = ["[#{code}]"]
        details.each { |k, v| lines << "#{k}: #{v}" } unless details.empty?
        lines.join("\n")
      end

      def render_progress(status:, detail: nil)
        detail ? "**#{status}** — #{detail}" : "**#{status}**"
      end
    end
  end
end
