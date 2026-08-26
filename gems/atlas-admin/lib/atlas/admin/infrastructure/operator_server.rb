# frozen_string_literal: true

require "rack"

module Atlas
  module Admin
    # Serves the operator Rack app. Prefers Puma when available; falls back to WEBrick.
    class OperatorServer
      DEFAULT_BIND = "127.0.0.1"
      DEFAULT_PORT = 3847

      def initialize(app:, bind: DEFAULT_BIND, port: DEFAULT_PORT)
        @app = app
        @bind = bind
        @port = Integer(port)
      end

      def start
        if puma?
          start_puma
        else
          WebrickServer.new(app: @app, bind: @bind, port: @port).start
        end
      end

      private

      def puma?
        require "puma"
        true
      rescue LoadError
        false
      end

      def start_puma
        require "puma"
        require "puma/configuration"
        conf = Puma::Configuration.new do |c|
          c.bind "tcp://#{@bind}:#{@port}"
          c.app @app
          c.threads 1, 4
        end
        launcher = Puma::Launcher.new(conf)
        %w[INT TERM].each { |sig| trap(sig) { launcher.stop } }
        launcher.run
      end
    end
  end
end
