# frozen_string_literal: true

require "json"

module Atlas
  module Mcp
    class StdioServer
      PROTOCOL_VERSION = "2024-11-05"

      def initialize(registry:, policy_gate: nil, whitelist: nil)
        @registry = registry
        @policy_gate = policy_gate
        @whitelist = whitelist || default_whitelist
      end

      def run
        loop do
          message = read_message
          break unless message

          response = handle(message)
          write_message(response) if response
        end
      end

      private

      def default_whitelist
        %w[read_file grep memory echo todo skill mcp.resource mcp.prompt]
      end

      def handle(message)
        id = message["id"]
        method = message["method"]
        params = message["params"] || {}

        case method
        when "initialize"
          result(id, {
                   protocolVersion: PROTOCOL_VERSION,
                   capabilities: { tools: {} },
                   serverInfo: { name: "atlas-mcp-server", version: VERSION }
                 })
        when "notifications/initialized"
          nil
        when "tools/list"
          tools = @whitelist.filter_map do |name|
            defn = @registry.instance_variable_get(:@tools)[name]
            next unless defn

            {
              name: name,
              description: defn.description,
              inputSchema: defn.llm_definition.dig(:function, :parameters) || { type: "object", properties: {} }
            }
          end
          result(id, { tools: tools })
        when "tools/call"
          name = params["name"]
          arguments = params["arguments"] || {}
          unless @whitelist.include?(name)
            return error(id, -32_602, "Tool not exposed: #{name}")
          end

          response = @registry.dispatch(name, arguments: arguments)
          result(id, { content: [{ type: "text", text: response.text_content }] })
        else
          error(id, -32_601, "Method not found: #{method}")
        end
      rescue StandardError => e
        error(id, -32_000, e.message)
      end

      def read_message
        headers = {}
        loop do
          line = $stdin.gets
          return nil unless line

          line = line.strip
          break if line.empty?

          key, value = line.split(": ", 2)
          headers[key.downcase] = value
        end

        length = headers["content-length"].to_i
        return nil if length.zero?

        JSON.parse($stdin.read(length))
      end

      def write_message(message)
        body = JSON.generate(message)
        $stdout.write("Content-Length: #{body.bytesize}\r\n\r\n#{body}")
        $stdout.flush
      end

      def result(id, payload)
        { jsonrpc: "2.0", id: id, result: payload }
      end

      def error(id, code, message)
        { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
      end
    end
  end
end
