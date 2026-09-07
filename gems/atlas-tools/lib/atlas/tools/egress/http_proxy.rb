# frozen_string_literal: true

require "socket"
require "uri"
require "net/http"

module Atlas
  module Tools
    module Egress
      # Minimal HTTP forward proxy with domain allowlist (EPIC-52).
      # Supports plain HTTP proxy requests; CONNECT returns 403 (TLS passthrough later).
      class HttpProxy
        DEFAULT_BIND = "127.0.0.1"
        DEFAULT_PORT = 19_443

        attr_reader :bind, :port, :profile, :thread

        def initialize(profile:, bind: DEFAULT_BIND, port: DEFAULT_PORT, audit: nil)
          @profile = profile.is_a?(NetworkProfile) ? profile : NetworkProfile.load(profile.to_s)
          @bind = bind
          @port = Integer(port)
          @audit = audit || ->(_e) {}
          @server = nil
          @thread = nil
          @stopping = false
        end

        def start
          return self if @thread&.alive?

          @stopping = false
          @server = TCPServer.new(@bind, @port)
          @thread = Thread.new { accept_loop }
          @thread.abort_on_exception = false
          self
        end

        def stop
          @stopping = true
          begin
            @server&.close
          rescue StandardError
            nil
          end
          @thread&.join(1)
          self
        end

        def running?
          @thread&.alive?
        end

        def proxy_url
          "http://#{@bind}:#{@port}"
        end

        private

        def accept_loop
          until @stopping
            begin
              client = @server.accept
            rescue IOError, Errno::EBADF
              break
            end
            Thread.new(client) { |c| handle(c) }
          end
        ensure
          begin
            @server&.close
          rescue StandardError
            nil
          end
        end

        def handle(client)
          request_line = client.gets.to_s
          headers = {}
          loop do
            line = client.gets
            break if line.nil? || line.strip.empty?

            k, v = line.split(":", 2)
            headers[k.to_s.strip.downcase] = v.to_s.strip
          end

          method, target, = request_line.split(/\s+/, 3)
          if method.to_s.upcase == "CONNECT"
            host, = target.to_s.split(":", 2)
            deny(client, host, "CONNECT not supported")
            return
          end

          uri = resolve_uri(target, headers["host"])
          unless uri
            client.print "HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n"
            return
          end

          unless @profile.host_allowed?(uri.host)
            @audit.call(EgressProxy::Event.new(decision: :deny, host: uri.host, profile_id: @profile.id, reason: "proxy deny"))
            client.print "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n"
            return
          end

          @audit.call(EgressProxy::Event.new(decision: :allow, host: uri.host, profile_id: @profile.id, reason: "proxy allow"))
          forward(client, method, uri, headers)
        rescue StandardError
          begin
            client.print "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n"
          rescue StandardError
            nil
          end
        ensure
          begin
            client.close
          rescue StandardError
            nil
          end
        end

        def resolve_uri(target, host_header)
          if target.to_s.start_with?("http://", "https://")
            URI.parse(target)
          elsif host_header
            URI.parse("http://#{host_header}#{target}")
          end
        rescue URI::InvalidURIError
          nil
        end

        def forward(client, method, uri, headers)
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") do |http|
            req_class = Net::HTTP.const_get(method.capitalize)
            req = req_class.new(uri)
            headers.each do |k, v|
              next if %w[host proxy-connection connection].include?(k)

              req[k] = v
            end
            res = http.request(req)
            client.print "HTTP/1.1 #{res.code} #{res.message}\r\n"
            res.each_header { |k, v| client.print "#{k}: #{v}\r\n" }
            client.print "\r\n"
            client.write(res.body) if res.body
          end
        end

        def deny(client, host, reason)
          @audit.call(EgressProxy::Event.new(decision: :deny, host: host.to_s, profile_id: @profile.id, reason: reason))
          client.print "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n"
        end
      end
    end
  end
end
