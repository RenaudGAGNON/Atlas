# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Atlas
  module Memory
    class QdrantHttpClient
      class Error < Atlas::Memory::Error; end

      def initialize(url:, http: Net::HTTP, open_timeout: 0.5, read_timeout: 2.0)
        @base = url.to_s.chomp("/")
        @http_class = http
        @open_timeout = open_timeout
        @read_timeout = read_timeout
      end

      def ping
        response = request(URI.parse("#{@base}/"), Net::HTTP::Get)
        response.is_a?(Net::HTTPSuccess)
      rescue StandardError
        false
      end

      def ensure_collection(name, size:)
        info = request(collection_uri(name), Net::HTTP::Get)
        return if info.is_a?(Net::HTTPSuccess)

        created = request(
          collection_uri(name),
          Net::HTTP::Put,
          { vectors: { size: size, distance: "Cosine" } }
        )
        raise Error, "ensure collection failed: #{created.code}" unless created.is_a?(Net::HTTPSuccess)

        nil
      end

      def upsert(collection:, id:, vector:, payload: {})
        uri = URI.parse("#{collection_uri(collection)}/points?wait=true")
        body = { points: [{ id: id, vector: vector, payload: payload }] }
        response = request(uri, Net::HTTP::Put, body)
        raise Error, "upsert failed: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        parse_json(response)
      end

      def search(collection:, vector:, limit:)
        uri = URI.parse("#{collection_uri(collection)}/points/search")
        body = { vector: vector, limit: limit, with_payload: true }
        response = request(uri, Net::HTTP::Post, body)
        raise Error, "search failed: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        payload = parse_json(response)
        Array(payload["result"] || payload[:result])
      end

      def delete_points(collection:, ids:)
        uri = URI.parse("#{collection_uri(collection)}/points/delete?wait=true")
        body = { points: Array(ids).map(&:to_s) }
        response = request(uri, Net::HTTP::Post, body)
        raise Error, "delete failed: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        parse_json(response)
      end

      private

      def collection_uri(name)
        URI.parse("#{@base}/collections/#{name}")
      end

      def request(uri, request_class, body = nil)
        @http_class.start(
          uri.host, uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: @open_timeout,
          read_timeout: @read_timeout
        ) do |http|
          request = request_class.new(uri)
          request["Content-Type"] = "application/json"
          request["Accept"] = "application/json"
          request.body = JSON.generate(body) if body
          http.request(request)
        end
      end

      def parse_json(response)
        JSON.parse(response.body.to_s)
      rescue JSON::ParserError
        {}
      end
    end
  end
end
