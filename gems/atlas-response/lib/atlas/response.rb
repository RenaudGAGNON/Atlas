# frozen_string_literal: true

require "atlas/types"

require_relative "response/version"
require_relative "response/codes"
require_relative "response/response_object"
require_relative "response/builder"
require_relative "response/cli_renderer"
require_relative "response/log_renderer"
require_relative "response/web_view_renderer"

module Atlas
  module Response
    module_function

    def build(&)
      Builder.new.tap { |b| b.instance_eval(&) }.to_response
    end

    def text(content, code: Codes::SUCCESS, details: {})
      build do |r|
        r.text content
        r.code code, details: details
      end
    end

    def denied(message = "Tool execution denied")
      build do |r|
        r.text message
        r.code Codes::TOOL_DENIED
      end
    end

    def validation_failed(message, details: {})
      build do |r|
        r.text message
        r.code Codes::VALIDATION_FAILED, details: details
      end
    end

    def web_view(html_or_path:, code: Codes::SUCCESS, details: {})
      html = resolve_html_or_path(html_or_path)
      build do |r|
        r.web_view html
        r.code code, details: details
      end
    end

    def resolve_html_or_path(html_or_path)
      path = html_or_path.to_s
      return File.read(path) if File.file?(path)

      path
    end
    private_class_method :resolve_html_or_path
  end
end
