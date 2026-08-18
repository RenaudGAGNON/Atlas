# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Mcp
    class HttpClient
      PROTOCOL_VERSION = StdioClient::PROTOCOL_VERSION

      def initialize(url:, headers: {}, http: Net::HTTP)
        @url = url.to_s
        @headers = headers
        @http_class = http
        @id = 0
      end

      def initialize_session
        params = {
          protocolVersion: PROTOCOL_VERSION,
          capabilities: {},
          clientInfo: { name: "atlas", version: VERSION }
        }
        request("initialize", params)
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
        nil
      end

      private

      def request(method, params)
        @id += 1
        payload = { jsonrpc: "2.0", id: @id, method: method, params: params }
        uri = URI.parse(@url)
        response = post(uri, payload)
        raise Error, "MCP HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        message = JSON.parse(response.body)
        raise Error, message["error"].inspect if message["error"]

        message["result"] || {}
      end

      def post(uri, payload)
        @http_class.start(
          uri.host,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: 2.0,
          read_timeout: 5.0
        ) do |http|
          request = Net::HTTP::Post.new(uri)
          @headers.each { |key, value| request[key] = value }
          request["Content-Type"] = "application/json"
          request["Accept"] = "application/json"
          request.body = JSON.generate(payload)
          http.request(request)
        end
      end
    end
  end
end
