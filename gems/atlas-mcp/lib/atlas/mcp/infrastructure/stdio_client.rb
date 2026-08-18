# frozen_string_literal: true

require "io/wait"
require "json"

module Atlas
  module Mcp
    class StdioClient
      PROTOCOL_VERSION = "2024-11-05"

      def initialize(command:, args: [], headers: {})
        @command = command
        @args = Array(args)
        @headers = headers || {}
        @id = 0
        start!
      end

      def initialize_session
        params = {
          protocolVersion: PROTOCOL_VERSION,
          capabilities: {},
          clientInfo: { name: "atlas", version: VERSION }
        }
        request("initialize", params)
        notify("notifications/initialized")
      end

      def list_tools
        result = request("tools/list", {})
        Array(result["tools"] || result[:tools])
      end

      def call_tool(name:, arguments: {})
        request("tools/call", { name: name, arguments: arguments })
      end

      def list_resources
        result = request("resources/list", {})
        Array(result["resources"] || result[:resources])
      end

      def read_resource(uri:)
        request("resources/read", { uri: uri })
      end

      def list_prompts
        result = request("prompts/list", {})
        Array(result["prompts"] || result[:prompts])
      end

      def get_prompt(name:, arguments: {})
        request("prompts/get", { name: name, arguments: arguments })
      end

      def close
        @stdin.close unless @stdin.nil? || @stdin.closed?
        @stdout.close unless @stdout.nil? || @stdout.closed?
        reap_child
      rescue IOError
        reap_child
      end

      private

      def start!
        stdin_r, stdin_w = IO.pipe
        stdout_r, stdout_w = IO.pipe
        @pid = spawn(@command, *@args, in: stdin_r, out: stdout_w, err: File::NULL)
        stdin_r.close
        stdout_w.close
        @stdin = stdin_w
        @stdout = stdout_r
      end

      def reap_child
        return unless @pid

        Process.kill("KILL", @pid)
        Process.wait(@pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      ensure
        @pid = nil
      end

      def notify(method, params = {})
        write_message({ jsonrpc: "2.0", method: method, params: params })
      end

      def request(method, params)
        @id += 1
        write_message({ jsonrpc: "2.0", id: @id, method: method, params: params })
        message = read_message
        raise Error, message["error"].inspect if message["error"]

        message["result"] || {}
      end

      def write_message(payload)
        json = JSON.generate(payload)
        lines = ["Content-Length: #{json.bytesize}"]
        @headers.each { |key, value| lines << "#{key}: #{value}" }
        @stdin.write("#{lines.join("\r\n")}\r\n\r\n#{json}")
        @stdin.flush
      end

      def read_message(timeout: 3)
        raise Error, "MCP read timeout" unless @stdout.wait_readable(timeout)

        headers = read_headers
        length = headers[/Content-Length:\s*(\d+)/i, 1].to_i
        raise Error, "MCP missing Content-Length" if length <= 0

        body = read_exactly(length)
        JSON.parse(body)
      end

      def read_headers
        headers = +""
        loop do
          line = @stdout.gets
          raise Error, "MCP server closed" if line.nil?

          headers << line
          break if headers.include?("\r\n\r\n") || headers.include?("\n\n")
        end
        headers
      end

      def read_exactly(size)
        buffer = +""
        while buffer.bytesize < size
          chunk = @stdout.read(size - buffer.bytesize)
          raise Error, "MCP server closed" if chunk.nil?

          buffer << chunk
        end
        buffer
      end
    end
  end
end
