# frozen_string_literal: true

require "yaml"

module Atlas
  module Mcp
    class ConfigLoader
      def initialize(path: nil)
        @path = path || File.expand_path("config/mcp.yml", Dir.pwd)
      end

      def call
        return { servers: [], inject_prompts: true, auth: nil } unless File.file?(@path)

        data = YAML.safe_load_file(@path, symbolize_names: true) || {}
        inject = data.key?(:inject_prompts) ? data[:inject_prompts] : true
        global_auth = normalize_auth(data[:auth])
        {
          inject_prompts: inject != false,
          auth: global_auth,
          servers: Array(data[:servers]).map { |server| normalize_server(server, global_auth) }
        }
      end

      private

      def normalize_server(server, global_auth)
        url = server[:url].to_s
        transport = server[:transport].to_s
        transport = "http" if transport.empty? && !url.empty?
        transport = "stdio" if transport.empty?
        {
          name: server[:name].to_s,
          transport: transport,
          command: server[:command].to_s,
          args: Array(server[:args]).map(&:to_s),
          url: url,
          auth: normalize_auth(server[:auth]) || global_auth
        }
      end

      def normalize_auth(raw)
        return nil if raw.nil? || raw.empty?

        {
          type: raw[:type].to_s,
          token_env: raw[:token_env].to_s,
          token: raw[:token].to_s,
          authorization_url: (raw[:authorization_url] || raw[:auth_url]).to_s,
          client_id: raw[:client_id].to_s,
          redirect_uri: raw[:redirect_uri].to_s
        }
      end
    end
  end
end
