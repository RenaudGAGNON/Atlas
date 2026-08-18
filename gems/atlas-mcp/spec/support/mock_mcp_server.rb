# frozen_string_literal: true

# Mock MCP stdio server for Atlas specs. Speaks JSON-RPC with Content-Length framing.
require "json"

WELCOME_URI = "mock://notes/welcome"
WELCOME_TEXT = "hello resource"
PROMPT_NAME = "triage_mail"
PROMPT_TEXT = "You classify inbound mail as newsletter, invoice, or other."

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

  [JSON.parse($stdin.read(length)), headers]
end

def write_message(payload)
  json = JSON.generate(payload)
  $stdout.write("Content-Length: #{json.bytesize}\r\n\r\n#{json}")
  $stdout.flush
end

REQUIRED_BEARER = ENV.fetch("MOCK_MCP_BEARER", "")

loop do
  payload = read_message
  break unless payload

  msg, headers = payload
  method = msg["method"].to_s
  next if method.start_with?("notifications/")

  id = msg["id"]
  if !REQUIRED_BEARER.empty? && !headers.to_s.match?(/Authorization:\s*Bearer\s+#{Regexp.escape(REQUIRED_BEARER)}/i)
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "error" => { "code" => -32_001, "message" => "unauthorized" }
    )
    next
  end

  case method
  when "initialize"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "protocolVersion" => "2024-11-05",
        "capabilities" => {
          "tools" => {},
          "resources" => {},
          "prompts" => {}
        },
        "serverInfo" => { "name" => "atlas-mock-mcp", "version" => "0.1.0" }
      }
    )
  when "tools/list"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "tools" => [
          {
            "name" => "echo_mcp",
            "description" => "Echo via MCP",
            "inputSchema" => {
              "type" => "object",
              "properties" => { "message" => { "type" => "string" } },
              "required" => ["message"]
            }
          }
        ]
      }
    )
  when "tools/call"
    args = msg.dig("params", "arguments") || {}
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "content" => [{ "type" => "text", "text" => "mcp:#{args['message']}" }]
      }
    )
  when "resources/list"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "resources" => [
          {
            "uri" => WELCOME_URI,
            "name" => "welcome",
            "mimeType" => "text/plain",
            "description" => "Welcome note"
          }
        ]
      }
    )
  when "resources/read"
    uri = msg.dig("params", "uri").to_s
    if uri == WELCOME_URI
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "result" => {
          "contents" => [
            { "uri" => uri, "mimeType" => "text/plain", "text" => WELCOME_TEXT }
          ]
        }
      )
    else
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "error" => { "code" => -32_002, "message" => "Unknown resource #{uri}" }
      )
    end
  when "prompts/list"
    write_message(
      "jsonrpc" => "2.0",
      "id" => id,
      "result" => {
        "prompts" => [
          {
            "name" => PROMPT_NAME,
            "description" => "Classify inbound mail",
            "arguments" => []
          }
        ]
      }
    )
  when "prompts/get"
    name = msg.dig("params", "name").to_s
    if name == PROMPT_NAME
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "result" => {
          "description" => "Classify inbound mail",
          "messages" => [
            {
              "role" => "user",
              "content" => { "type" => "text", "text" => PROMPT_TEXT }
            }
          ]
        }
      )
    else
      write_message(
        "jsonrpc" => "2.0",
        "id" => id,
        "error" => { "code" => -32_002, "message" => "Unknown prompt #{name}" }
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
