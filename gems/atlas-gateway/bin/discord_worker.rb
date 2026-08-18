#!/usr/bin/env ruby
# frozen_string_literal: true

# Discord subprocess worker — loads discordrb-next and speaks JSON lines on stdin/stdout.
# Token is read from ENV only (never logged).

require "json"

def emit(payload)
  $stdout.puts(JSON.generate(payload))
  $stdout.flush
end

def emit_slash(event, command, options: {})
  emit(
    type: "slash_command",
    user_id: event.user.id.to_s,
    channel_id: event.channel.id.to_s,
    interaction_id: event.id.to_s,
    command: command,
    options: options
  )
end

def read_outbound_commands(bot)
  $stdin.each_line do |line|
    message = JSON.parse(line, symbolize_names: true)
    case message[:type].to_s
    when "shutdown"
      bot.stop
      break
    when "send_message"
      channel = bot.channel(message[:channel_id].to_i)
      channel&.send_message(message[:content].to_s)
    when "reply"
      channel = bot.channel(message[:channel_id].to_i)
      channel&.send_message(message[:content].to_s)
    when "edit_message"
      channel = bot.channel(message[:channel_id].to_i)
      msg = channel&.message(message[:message_id].to_i)
      msg&.edit(content: message[:content].to_s)
    end
  rescue JSON::ParserError => e
    emit(type: "worker_error", message: e.message)
  end
end

def run_echo_worker
  $stdout.sync = true
  emit(type: "ready", bot_id: "echo-bot")

  $stdin.each_line do |line|
    message = JSON.parse(line, symbolize_names: true)
    break if message[:type].to_s == "shutdown"
  end
end

def run_discord_worker
  require "discordrb"

  token = ENV.fetch("DISCORD_BOT_TOKEN", nil)
  abort "missing DISCORD_BOT_TOKEN" if token.nil? || token.empty?

  bot = Discordrb::Bot.new(token: token)

  bot.ready do |_event|
    emit(type: "ready", bot_id: bot.profile.id.to_s)
  end

  bot.message do |event|
    next if event.author.bot?

    emit(
      type: "message_received",
      user_id: event.author.id.to_s,
      channel_id: event.channel.id.to_s,
      message_id: event.message.id.to_s,
      content: event.content.to_s
    )
  end

  bot.application_command(:new) do |event|
    emit_slash(event, "new")
  end

  bot.application_command(:model) do |event|
    model = event.options["model"] if event.respond_to?(:options)
    emit_slash(event, "model", options: { model: model })
  end

  bot.application_command(:stop) do |event|
    emit_slash(event, "stop")
  end

  bot.application_command(:usage) do |event|
    emit_slash(event, "usage")
  end

  reader = Thread.new { read_outbound_commands(bot) }
  bot.run(true)
  reader.join
rescue LoadError => e
  emit(type: "worker_error", message: "discordrb load failed: #{e.message}")
  exit 1
end

if ENV.fetch("DISCORD_WORKER_MODE", "live") == "echo"
  run_echo_worker
else
  run_discord_worker
end
