#!/usr/bin/env ruby
# frozen_string_literal: true

# Validate DISCORD_BOT_TOKEN against Discord REST (GET /users/@me).
# Never commit tokens. Never run from CI.

require "bundler/setup"
require "atlas/gateway"

Atlas::Gateway::LivePreflight.load_env_file
result = Atlas::Gateway::LivePreflight.new.call
if result.failure?
  warn result.failure.message
  warn "Export DISCORD_BOT_TOKEN (and DISCORD_APPLICATION_ID to list slash commands). Never commit them."
  exit 1
end

puts Atlas::Gateway::LivePreflight.report(result.value!)
puts
puts Atlas::Gateway::LivePreflight.remaining_live_steps
