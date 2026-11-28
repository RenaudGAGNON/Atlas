# frozen_string_literal: true

Atlas.tool("text.slugify") do
  description "Convert text into a lowercase URL-safe slug"

  params do
    required(:text).filled(:string)
    optional(:max_length).maybe(:integer)
  end

  execute do |text:, max_length: 64, **_|
    slug = text.to_s.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
    limit = (max_length || 64).to_i
    slug = slug[0, limit] if limit.positive?
    Atlas::Response.text(slug, details: { slug: slug })
  end
end
