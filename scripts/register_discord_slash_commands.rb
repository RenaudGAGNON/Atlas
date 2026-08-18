#!/usr/bin/env ruby
# frozen_string_literal: true

# Register Discord slash commands for the Atlas gateway bot.
# Requires DISCORD_BOT_TOKEN and DISCORD_APPLICATION_ID (never commit real values).

require "json"
require "net/http"
require "uri"

APPLICATION_ID = ENV.fetch("DISCORD_APPLICATION_ID", nil)
TOKEN = ENV.fetch("DISCORD_BOT_TOKEN", nil)

abort "DISCORD_APPLICATION_ID required" if APPLICATION_ID.nil? || APPLICATION_ID.strip.empty?
abort "DISCORD_BOT_TOKEN required" if TOKEN.nil? || TOKEN.strip.empty?

COMMANDS = [
  { name: "new", description: "Start a new Atlas session", type: 1 },
  {
    name: "model",
    description: "Select model for the current session",
    type: 1,
    options: [
      {
        name: "model",
        description: "Model name",
        type: 3,
        required: true
      }
    ]
  },
  { name: "stop", description: "Stop the active Atlas turn", type: 1 },
  { name: "usage", description: "Show token usage for the session", type: 1 }
].freeze

uri = URI("https://discord.com/api/v10/applications/#{APPLICATION_ID}/commands")
request = Net::HTTP::Put.new(uri)
request["Authorization"] = "Bot #{TOKEN}"
request["Content-Type"] = "application/json"
request.body = JSON.generate(COMMANDS)

response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
  http.request(request)
end

unless response.is_a?(Net::HTTPSuccess)
  warn "Discord API error #{response.code}: #{response.body}"
  exit 1
end

registered = JSON.parse(response.body)
puts JSON.generate(registered: registered.map { |cmd| cmd["name"] }, count: registered.size)
