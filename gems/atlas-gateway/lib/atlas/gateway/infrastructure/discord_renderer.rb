# frozen_string_literal: true

module Atlas
  module Gateway
    class DiscordRenderer
      # Discord message content hard limit (characters).
      CONTENT_LIMIT = 2000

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

      # Split text into Discord-safe chunks, preferring paragraph/line/word breaks.
      def chunk_content(text, limit: CONTENT_LIMIT)
        remaining = text.to_s
        return [remaining] if remaining.length <= limit

        chunks = []
        while remaining.length > limit
          slice = remaining[0, limit]
          cut = soft_break_index(slice)
          # Avoid tiny leading chunks when the only soft break is early.
          cut = limit if cut.nil? || cut <= 0 || cut < (limit / 2)
          chunks << remaining[0, cut].rstrip
          remaining = remaining[cut..].to_s.lstrip
        end
        chunks << remaining unless remaining.empty?
        chunks
      end

      def truncate_content(text, limit: CONTENT_LIMIT)
        content = text.to_s
        return content if content.length <= limit

        ellipsis = "…"
        "#{content[0, limit - ellipsis.length]}#{ellipsis}"
      end

      # Discord thread names are limited to 100 characters.
      def self.thread_title(text, limit: 100)
        title = text.to_s.strip.gsub(/\s+/, " ")
        title = "Atlas" if title.empty?
        title.length > limit ? "#{title[0, limit - 1]}…" : title
      end

      private

      def soft_break_index(slice)
        slice.rindex("\n\n") || slice.rindex("\n") || slice.rindex(" ") || slice.rindex("\t")
      end
    end
  end
end
