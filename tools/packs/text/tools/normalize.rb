# frozen_string_literal: true

Atlas.tool("text.normalize") do
  description "Collapse whitespace and trim a text blob"

  params do
    required(:text).filled(:string)
  end

  execute do |text:, **_|
    normalized = text.to_s.gsub(/\s+/, " ").strip
    Atlas::Response.text(normalized, details: { length: normalized.length })
  end
end
