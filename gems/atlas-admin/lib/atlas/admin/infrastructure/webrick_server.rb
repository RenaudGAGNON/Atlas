# frozen_string_literal: true

require "stringio"
require "webrick"

module Atlas
  module Admin
    class WebrickServer
      DEFAULT_BIND = "127.0.0.1"
      DEFAULT_PORT = 3847

      def initialize(app:, bind: DEFAULT_BIND, port: DEFAULT_PORT)
        @app = app
        @bind = bind
        @port = Integer(port)
      end

      def start
        http = WEBrick::HTTPServer.new(
          BindAddress: @bind,
          Port: @port,
          Logger: WEBrick::Log.new(File::NULL),
          AccessLog: []
        )
        http.mount_proc("/") { |req, res| handle(req, res) }
        %w[INT TERM].each { |signal| trap(signal) { http.shutdown } }
        http.start
      end

      private

      def handle(req, res)
        status, headers, body = @app.call(rack_env(req))
        res.status = status
        headers.each { |key, value| res[key] = value }
        res.body = Array(body).join
      end

      def rack_env(req)
        {
          "REQUEST_METHOD" => req.request_method,
          "SCRIPT_NAME" => "",
          "PATH_INFO" => req.path,
          "QUERY_STRING" => req.query_string.to_s,
          "SERVER_NAME" => @bind,
          "SERVER_PORT" => @port.to_s,
          "rack.input" => StringIO.new(req.body.to_s),
          "rack.errors" => $stderr,
          "rack.url_scheme" => "http"
        }
      end
    end
  end
end
