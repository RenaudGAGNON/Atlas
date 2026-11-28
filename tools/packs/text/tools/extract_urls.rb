# frozen_string_literal: true

Atlas.tool("text.extract_urls") do
  description "Extract http(s) URLs from text"

  params do
    required(:text).filled(:string)
  end

  execute do |text:, **_|
    urls = text.to_s.scan(%r{https?://[^\s<>"'\)\]]+}).uniq
    Atlas::Response.text(urls.join("\n"), details: { urls: urls, count: urls.size })
  end
end
