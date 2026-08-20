# frozen_string_literal: true

require "json"
require "socket"
require "webrick"

module Atlas
  module Mcp
    module SpecSupport
      class MockHttpServer
        TOOL_NAME = "echo_http"
        RESOURCE_URI = "mock://http/welcome"
        PROMPT_NAME = "http_triage"

        attr_reader :url, :requests

        def initialize(bearer: nil)
          @bearer = bearer
          @requests = []
          port = ephemeral_port
          @server = WEBrick::HTTPServer.new(
            BindAddress: "127.0.0.1",
            Port: port,
            Logger: WEBrick::Log.new(File::NULL),
            AccessLog: []
          )
          @server.mount_proc("/") { |req, res| handle(req, res) }
          @url = "http://127.0.0.1:#{port}/mcp"
          @thread = Thread.new { @server.start }
          wait_until_running
        end

        def shutdown
          @server.shutdown
          @thread.join(2)
        end

        private

        def ephemeral_port
          tcp = TCPServer.new("127.0.0.1", 0)
          tcp.addr[1]
        ensure
          tcp&.close
        end

        def wait_until_running
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2.0
          sleep 0.01 until @server.status == :Running ||
                           Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        end

        def handle(req, res)
          @requests << { authorization: req["Authorization"], body: req.body.to_s }
          if @bearer && req["Authorization"] != "Bearer #{@bearer}"
            write_json(res, 401, jsonrpc_error(nil, -32_001, "unauthorized"))
            return
          end

          message = JSON.parse(req.body.to_s)
          id = message["id"]
          result = dispatch(message["method"].to_s, message["params"] || {})
          write_json(res, 200, { "jsonrpc" => "2.0", "id" => id, "result" => result })
        rescue StandardError => e
          write_json(res, 500, jsonrpc_error(nil, -32_600, e.message))
        end

        def dispatch(method, params)
          case method
          when "initialize"
            {
              "protocolVersion" => HttpClient::PROTOCOL_VERSION,
              "capabilities" => { "tools" => {}, "resources" => {}, "prompts" => {} },
              "serverInfo" => { "name" => "atlas-mock-mcp-http", "version" => "0.1.0" }
            }
          when "tools/list"
            {
              "tools" => [
                {
                  "name" => TOOL_NAME,
                  "description" => "Echo via MCP HTTP",
                  "inputSchema" => {
                    "type" => "object",
                    "properties" => { "message" => { "type" => "string" } },
                    "required" => ["message"]
                  }
                }
              ]
            }
          when "tools/call"
            message = params["arguments"]&.fetch("message", nil) || params.dig(:arguments, :message)
            { "content" => [{ "type" => "text", "text" => "http:#{message}" }] }
          when "resources/list"
            { "resources" => [{ "uri" => RESOURCE_URI, "name" => "welcome", "mimeType" => "text/plain" }] }
          when "resources/read"
            { "contents" => [{ "uri" => RESOURCE_URI, "mimeType" => "text/plain", "text" => "hello http resource" }] }
          when "prompts/list"
            { "prompts" => [{ "name" => PROMPT_NAME, "description" => "HTTP triage", "arguments" => [] }] }
          when "prompts/get"
            {
              "description" => "HTTP triage",
              "messages" => [{ "role" => "user", "content" => { "type" => "text", "text" => "classify over http" } }]
            }
          else
            {}
          end
        end

        def jsonrpc_error(id, code, message)
          { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
        end

        def write_json(res, status, payload)
          res.status = status
          res["Content-Type"] = "application/json"
          res.body = JSON.generate(payload)
        end
      end
    end
  end
end
