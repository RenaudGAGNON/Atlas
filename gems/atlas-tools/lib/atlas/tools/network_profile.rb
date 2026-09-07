# frozen_string_literal: true

require "yaml"

module Atlas
  module Tools
    # Declarative egress allowlist (EPIC-52).
    class NetworkProfile
      attr_reader :id, :allow_hosts, :deny_all, :proxy_url

      def initialize(id:, allow_hosts: [], deny_all: false, proxy_url: nil)
        @id = id.to_s
        @allow_hosts = Array(allow_hosts).map(&:to_s)
        @deny_all = deny_all == true || (@allow_hosts.empty? && id.to_s == "deny-all")
        @proxy_url = proxy_url&.to_s
      end

      def self.load(id, config_root: nil)
        root = config_root || default_root
        path = File.join(root, "config/network_profiles", "#{id}.yml")
        return deny_all_profile(id) unless File.file?(path)

        raw = YAML.safe_load_file(path) || {}
        data = raw["network_profile"] || raw
        new(
          id: data["id"] || id,
          allow_hosts: data["allow_hosts"] || [],
          deny_all: data["deny_all"],
          proxy_url: data["proxy_url"]
        )
      rescue StandardError
        deny_all_profile(id)
      end

      def self.deny_all_profile(id = "deny-all")
        new(id: id, allow_hosts: [], deny_all: true)
      end

      def host_allowed?(host)
        return false if deny_all
        return true if allow_hosts.empty?

        ShellFilter.host_allowed?(host, allow_hosts)
      end

      def sandbox_env
        return {} if proxy_url.to_s.empty?

        {
          "HTTP_PROXY" => proxy_url,
          "HTTPS_PROXY" => proxy_url,
          "http_proxy" => proxy_url,
          "https_proxy" => proxy_url
        }
      end

      def self.default_root
        env = ENV.fetch("ATLAS_ROOT", nil)
        return File.expand_path(env) if env && !env.empty?

        File.expand_path("../../../../..", __dir__)
      end
    end
  end
end
