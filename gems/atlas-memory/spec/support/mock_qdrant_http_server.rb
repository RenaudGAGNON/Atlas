# frozen_string_literal: true

require "json"
require "socket"
require "webrick"

module Atlas
  module Memory
    module SpecSupport
      class MockQdrantHttpServer
        attr_reader :url, :requests, :collections

        def initialize(fail_search: false)
          @fail_search = fail_search
          @requests = []
          @collections = {}
          port = ephemeral_port
          @server = WEBrick::HTTPServer.new(
            BindAddress: "127.0.0.1",
            Port: port,
            Logger: WEBrick::Log.new(File::NULL),
            AccessLog: []
          )
          @server.mount_proc("/") { |req, res| handle(req, res) }
          @url = "http://127.0.0.1:#{port}"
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
          @requests << { method: req.request_method, path: req.path, body: req.body.to_s }
          return write_json(res, 200, { "status" => "ok" }) if req.request_method == "GET" && req.path == "/"

          if (match = req.path.match(%r{\A/collections/([^/]+)\z}))
            return handle_collection(req, res, match[1])
          end

          if (match = req.path.match(%r{\A/collections/([^/]+)/points}))
            return handle_points(req, res, match[1])
          end

          write_json(res, 404, { "status" => { "error" => "not found" } })
        end

        def handle_collection(req, res, name)
          case req.request_method
          when "GET"
            if @collections.key?(name)
              write_json(res, 200, { "result" => { "status" => "green" } })
            else
              write_json(res, 404, { "status" => { "error" => "not found" } })
            end
          when "PUT"
            payload = JSON.parse(req.body.to_s)
            size = payload.dig("vectors", "size")
            @collections[name] ||= { "size" => size, "points" => {} }
            write_json(res, 200, { "result" => true, "status" => "ok" })
          else
            write_json(res, 405, { "status" => { "error" => "method not allowed" } })
          end
        end

        def handle_points(req, res, name)
          collection = @collections[name] ||= { "size" => nil, "points" => {} }
          case req.request_method
          when "PUT"
            payload = JSON.parse(req.body.to_s)
            Array(payload["points"]).each do |point|
              collection["points"][point["id"].to_s] = point
            end
            write_json(res, 200, { "result" => { "status" => "ok" }, "status" => "ok" })
          when "POST"
            if req.path.end_with?("/points/delete") || req.path.include?("/points/delete")
              payload = JSON.parse(req.body.to_s)
              Array(payload["points"]).each { |id| collection["points"].delete(id.to_s) }
              return write_json(res, 200, { "result" => { "status" => "ok" }, "status" => "ok" })
            end

            return write_json(res, 500, { "status" => { "error" => "search failed" } }) if @fail_search

            payload = JSON.parse(req.body.to_s)
            query = Array(payload["vector"]).map(&:to_f)
            limit = (payload["limit"] || 10).to_i
            ranked = collection["points"].map do |id, point|
              { "id" => id, "score" => cosine(query, Array(point["vector"]).map(&:to_f)), "payload" => point["payload"] }
            end.sort_by { |hit| -hit["score"] }.first(limit)
            write_json(res, 200, { "result" => ranked, "status" => "ok" })
          else
            write_json(res, 405, { "status" => { "error" => "method not allowed" } })
          end
        end

        def cosine(a, b)
          return 0.0 if a.empty? || b.empty? || a.size != b.size

          dot = a.zip(b).sum { |x, y| x * y }
          mag_a = Math.sqrt(a.sum { |x| x * x })
          mag_b = Math.sqrt(b.sum { |x| x * x })
          return 0.0 if mag_a.zero? || mag_b.zero?

          dot / (mag_a * mag_b)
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
