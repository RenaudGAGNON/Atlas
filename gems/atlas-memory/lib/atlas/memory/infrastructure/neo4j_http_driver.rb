# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Memory
    class Neo4jHttpDriver
      def initialize(uri:, user: "neo4j", password: "atlasdev", http: Net::HTTP)
        @base_uri = http_base_uri(uri)
        @user = user
        @password = password
        @http_class = http
      end

      def ping
        uri = URI.join(@base_uri, "/")
        response = request(uri, Net::HTTP::Get)
        response.is_a?(Net::HTTPSuccess)
      rescue StandardError
        false
      end

      def run(cypher, params = {})
        uri = URI.join(@base_uri, "/db/neo4j/tx/commit")
        body = {
          statements: [{ statement: cypher, parameters: params }]
        }
        response = request(uri, Net::HTTP::Post, body)
        raise Error, "Neo4j query failed: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        payload = JSON.parse(response.body)
        errors = payload["errors"] || []
        raise Error, errors.map { |err| err["message"] }.join("; ") unless errors.empty?

        payload.dig("results", 0, "data") || []
      end

      private

      def http_base_uri(uri)
        parsed = URI.parse(uri.to_s)
        host = parsed.host || "localhost"
        port = parsed.port || default_port(parsed.scheme)
        scheme = parsed.scheme == "https" ? "https" : "http"
        URI.parse("#{scheme}://#{host}:#{bolt_to_http_port(port)}/")
      end

      def default_port(scheme)
        scheme == "bolt" || scheme == "neo4j" ? 7687 : 7474
      end

      def bolt_to_http_port(port)
        port == 7687 ? 7474 : port
      end

      def request(uri, request_class, body = nil)
        @http_class.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 1.0, read_timeout: 5.0) do |http|
          request = request_class.new(uri)
          request.basic_auth(@user, @password)
          request["Content-Type"] = "application/json"
          request["Accept"] = "application/json"
          request.body = JSON.generate(body) if body
          http.request(request)
        end
      end
    end
  end
end
