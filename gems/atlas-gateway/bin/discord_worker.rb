#!/usr/bin/env ruby
# frozen_string_literal: true

# Discord subprocess worker — loads discordrb and speaks JSON lines on stdin/stdout.
# Token is read from ENV only (never logged).

require "json"

def emit(payload)
  $stdout.puts(JSON.generate(payload))
  $stdout.flush
end

def require_discordrb!
  original = $stdout
  $stdout = $stderr
  require "discordrb"
ensure
  $stdout = original if original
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

AUDIO_CONTENT_TYPES = %w[
  audio/ogg audio/mpeg audio/mp3 audio/mp4 audio/m4a audio/wav audio/x-wav
  audio/webm audio/flac audio/aac video/webm
].freeze
AUDIO_EXTENSIONS = %w[.ogg .oga .mp3 .mp4 .m4a .wav .webm .flac .aac .opus].freeze

IMAGE_CONTENT_TYPES = %w[
  image/png image/jpeg image/jpg image/gif image/webp image/bmp
].freeze
IMAGE_EXTENSIONS = %w[.png .jpg .jpeg .gif .webp .bmp].freeze

def attachment_content_type(attachment)
  if attachment.respond_to?(:content_type)
    (attachment.content_type.to_s.downcase.split(";", 2).first || "").strip
  else
    ""
  end
end

def audio_attachment?(attachment)
  type = attachment_content_type(attachment)
  return true if AUDIO_CONTENT_TYPES.include?(type)
  return true if type.start_with?("audio/")

  name = attachment.respond_to?(:filename) ? attachment.filename.to_s : ""
  AUDIO_EXTENSIONS.include?(File.extname(name).downcase)
end

def image_attachment?(attachment)
  type = attachment_content_type(attachment)
  return true if IMAGE_CONTENT_TYPES.include?(type)
  return true if type.start_with?("image/")

  name = attachment.respond_to?(:filename) ? attachment.filename.to_s : ""
  IMAGE_EXTENSIONS.include?(File.extname(name).downcase)
end

def serialize_media_attachments(message)
  attachments = message.respond_to?(:attachments) ? Array(message.attachments) : []
  attachments.filter_map do |attachment|
    next unless audio_attachment?(attachment) || image_attachment?(attachment)

    {
      id: attachment.id.to_s,
      url: attachment.url.to_s,
      filename: attachment.filename.to_s,
      content_type: (attachment.respond_to?(:content_type) ? attachment.content_type : nil).to_s,
      size: attachment.respond_to?(:size) ? attachment.size.to_i : nil
    }
  end
end

def deliver(bot, message)
  channel_id = message[:channel_id]
  content = message[:content].to_s
  # Prefer REST send by ID — cache lookup fails for some DM channels.
  bot.send_message(channel_id, content)
rescue StandardError => e
  emit(type: "worker_error", message: "deliver failed (#{channel_id}): #{e.class}: #{e.message}")
end

def start_thread(bot, message)
  channel_id = message[:channel_id]
  message_id = message[:message_id].to_s
  request_id = message[:request_id]
  name = message[:name].to_s.strip
  name = "Atlas" if name.empty?
  name = name[0, 100]
  duration = (message[:auto_archive_duration] || 1440).to_i

  if channel_id.to_s.empty? || message_id.empty?
    emit(type: "thread_error", request_id: request_id, message: "start_thread missing channel_id or message_id")
    return
  end

  raw = Discordrb::API::Channel.start_thread_with_message(
    bot.token,
    channel_id,
    message_id,
    name,
    duration
  )
  data = JSON.parse(raw)
  emit(
    type: "thread_created",
    request_id: request_id,
    discord_thread_id: data["id"].to_s,
    parent_channel_id: channel_id.to_s,
    name: data["name"].to_s
  )
rescue StandardError => e
  emit(type: "thread_error", request_id: request_id, message: "#{e.class}: #{e.message}")
end

def edit_delivered(bot, message)
  channel_id = message[:channel_id]
  message_id = message[:message_id].to_s
  content = message[:content].to_s
  return emit(type: "worker_error", message: "edit_message missing ids") if channel_id.to_s.empty? || message_id.empty?
  return emit(type: "worker_error", message: "edit_message rejected non-numeric id #{message_id}") unless message_id.match?(/\A\d+\z/)

  Discordrb::API::Channel.edit_message(bot.token, channel_id, message_id, content)
rescue StandardError => e
  emit(type: "worker_error", message: "edit failed (#{channel_id}/#{message_id}): #{e.class}: #{e.message}")
end

def read_outbound_commands(bot)
  $stdin.each_line do |line|
    message = JSON.parse(line, symbolize_names: true)
    case message[:type].to_s
    when "shutdown"
      bot.stop
      break
    when "send_message", "reply"
      deliver(bot, message)
    when "edit_message"
      edit_delivered(bot, message)
    when "start_thread"
      start_thread(bot, message)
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
  # discordrb voice probes libsodium and `puts` a warning to stdout — that
  # pollutes the JSON-line IPC channel. Silence stdout only during require.
  require_discordrb!

  token = ENV.fetch("DISCORD_BOT_TOKEN", nil)
  abort "missing DISCORD_BOT_TOKEN" if token.nil? || token.empty?

  # discordrb 3.8 INTENTS omits MESSAGE_CONTENT (1 << 15). Request it explicitly and
  # skip privileged members/presences so the portal only needs Message Content Intent.
  message_content = 1 << 15
  intents = Discordrb::UNPRIVILEGED_INTENTS | message_content
  bot = Discordrb::Bot.new(token: token, intents: intents, ignore_bots: true)

  bot.ready do |_event|
    emit(type: "ready", bot_id: bot.profile.id.to_s)
  end

  bot.message do |event|
    # DM authors are Discordrb::Recipient (no #bot?); use bot_account?.
    next if event.author.respond_to?(:bot_account?) && event.author.bot_account?

    channel = event.channel
    in_thread = channel.respond_to?(:thread?) && channel.thread?
    attachments = serialize_media_attachments(event.message)
    # Skip empty text with no media (stickers / embeds / noise).
    next if event.content.to_s.strip.empty? && attachments.empty?

    warn "[discord_worker] message_received user=#{event.author.id} dm=#{channel.pm?} thread=#{in_thread} content_len=#{event.content.to_s.length} media=#{attachments.size}"
    emit(
      type: "message_received",
      user_id: event.author.id.to_s,
      channel_id: channel.id.to_s,
      message_id: event.message.id.to_s,
      content: event.content.to_s,
      attachments: attachments,
      in_thread: in_thread,
      parent_channel_id: in_thread && channel.parent_id ? channel.parent_id.to_s : nil,
      is_dm: channel.pm?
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

  bot.application_command(:team) do |event|
    team = event.options["team"] || event.options["name"] if event.respond_to?(:options)
    emit_slash(event, "team", options: { team: team }.compact)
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
