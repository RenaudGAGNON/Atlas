#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"

$stdout.sync = true
emit = lambda do |payload|
  $stdout.puts(JSON.generate(payload))
  $stdout.flush
end

emit.call(type: "ready", bot_id: "fake-bot")

$stdin.each_line do |line|
  inbound = JSON.parse(line, symbolize_names: true)
  case inbound[:type].to_s
  when "shutdown"
    emit.call(type: "worker_exit", code: 0)
    break
  when "inject"
    event = JSON.parse(JSON.generate(inbound[:event]), symbolize_names: true)
    emit.call(event)
  when "crash"
    emit.call(type: "worker_exit", code: 1)
    exit 1
  end
end
