# frozen_string_literal: true

# One-shot MCP client: initialize + tools/call bench_token, print the token.
require "json"
require "open3"

ROOT = File.expand_path("..", __dir__)
SERVER = File.join(ROOT, "tools/mcp_server.rb")

def write_msg(io, payload)
  json = JSON.generate(payload)
  io.write("Content-Length: #{json.bytesize}\r\n\r\n#{json}")
  io.flush
end

def read_msg(io)
  headers = +""
  loop do
    line = io.gets
    raise "mcp server closed" if line.nil?

    headers << line
    break if headers.include?("\r\n\r\n") || headers.include?("\n\n")
  end
  length = headers[/Content-Length:\s*(\d+)/i, 1].to_i
  raise "bad Content-Length" if length <= 0

  JSON.parse(io.read(length))
end

Open3.popen2("ruby", SERVER) do |stdin, stdout, wait|
  write_msg(stdin, {
    jsonrpc: "2.0", id: 1, method: "initialize",
    params: { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "bench", version: "1" } }
  })
  read_msg(stdout)
  write_msg(stdin, { jsonrpc: "2.0", method: "notifications/initialized" })
  write_msg(stdin, { jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "bench_token", arguments: {} } })
  result = read_msg(stdout)
  text = result.dig("result", "content", 0, "text").to_s
  raise "empty token: #{result.inspect}" if text.empty?

  puts text
  stdin.close
  wait.value
end
