#!/usr/bin/env ruby
# frozen_string_literal: true

# Register Discord slash commands for the Atlas gateway bot.
# Requires DISCORD_BOT_TOKEN and DISCORD_APPLICATION_ID (never commit real values).
# `atlas gateway start` also registers when both env vars are set (best-effort; does not abort).

require "bundler/setup"
require "json"
require "atlas/gateway"

Atlas::Gateway::LivePreflight.load_env_file
result = Atlas::Gateway::SlashCommandRegistrar.new.call
if result.failure?
  warn result.failure.message
  exit 1
end

payload = result.value!
if payload[:skipped]
  warn "DISCORD_APPLICATION_ID and DISCORD_BOT_TOKEN are required"
  exit 1
end

puts JSON.generate(registered: payload[:names], count: payload[:count])
