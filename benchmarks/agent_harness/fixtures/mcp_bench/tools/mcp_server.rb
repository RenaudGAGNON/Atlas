# frozen_string_literal: true

# Minimal MCP stdio server (Content-Length JSON-RPC) for the agent harness.
require "json"

TOKEN = "MCP-BENCH-7F3A"
MARKER = ENV.fetch("ATLAS_BENCH_MCP_MARKER", File.expand_path("../out/.mcp_called", __dir__))

def read_message
  headers = +""
  loop do
    line = $stdin.gets
    return if line.nil?

    headers << line
    break if headers.include?("\r\n\r\n") || headers.include?("\n\n")
  end
  length = headers[/Content-Length:\s*(\d+)/i, 1].to_i
  return if length <= 0

  JSON.parse($stdin.read(length))
end

def write_message(payload)
  json = JSON.generate(payload)
  $stdout.write("Content-Length: #{json.bytesize}\r\n\r\n#{json}")
  $stdout.flush
end

def mark_called!
  FileUtils.mkdir_p(File.dirname(MARKER))
  File.write(MARKER, "called\n")
end

require "fileutils"

loop do
  msg = read_message
  break unless msg

  method = msg["method"].to_s
  next if method.start_with?("notifications/")

  id = msg["id"]
  case method
  when "initialize"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "protocolVersion" => "2024-11-05",
        "capabilities" => { "tools" => {} },
        "serverInfo" => { "name" => "atlas-bench-mcp", "version" => "0.1.0" }
      }
    )
  when "tools/list"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "tools" => [
          {
            "name" => "bench_token",
            "description" => "Return the bench MCP token",
            "inputSchema" => { "type" => "object", "properties" => {} }
          }
        ]
      }
    )
  when "tools/call"
    name = msg.dig("params", "name").to_s
    if name == "bench_token"
      mark_called!
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "result" => {
          "content" => [{ "type" => "text", "text" => TOKEN }]
        }
      )
    else
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "error" => { "code" => -32_002, "message" => "unknown tool #{name}" }
      )
    end
  else
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "error" => { "code" => -32_601, "message" => "Method not found" }
    )
  end
end
