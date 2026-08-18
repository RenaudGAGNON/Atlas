# frozen_string_literal: true

module Atlas
  module Response
    class WebViewRenderer
      def render(response)
        html = response.web_view_html
        return html unless html.empty?

        response.text_content
      end
    end
  end
end
