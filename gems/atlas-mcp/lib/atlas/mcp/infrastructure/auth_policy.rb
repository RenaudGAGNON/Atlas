# frozen_string_literal: true

module Atlas
  module Mcp
    module AuthPolicy
      OAUTH_TYPES = %w[oauth oauth2 authorization_code].freeze
      OAUTH_KEYS = %i[authorization_url auth_url client_id client_secret redirect_uri oauth].freeze

      module_function

      def assert_supported!(auth)
        return unless oauth?(auth)

        raise Error.new(
          "OAuth interactive MCP is not supported (authorization dance is out of scope)",
          code: :MCP_OAUTH_UNSUPPORTED
        )
      end

      def oauth?(auth)
        auth = normalize_auth(auth)
        return false if auth.empty?

        type = auth[:type].to_s.downcase
        return true if OAUTH_TYPES.include?(type)

        OAUTH_KEYS.any? { |key| present?(auth[key]) }
      end

      def request_headers(auth = nil, broker: nil, agent_id: nil, **kwargs)
        auth = kwargs unless kwargs.empty?
        auth = normalize_auth(auth)
        return {} if auth.empty? || oauth?(auth)

        if broker && !auth[:token_env].to_s.empty?
          minted = broker.mint(scope: "mcp:bearer", action_digest: "mcp", agent_id: agent_id || "mcp")
          if minted[:ok]
            proxied = broker.proxy(kind: "mcp", params: { auth: auth }, handle: minted[:handle])
            token = broker.respond_to?(:bearer_for_scope) ? broker.bearer_for_scope("mcp:bearer") : ""
            return { "Authorization" => "Bearer #{token}" } if proxied[:ok] && !token.empty?
          end
        end

        token = bearer_token(auth)
        return {} if token.empty?

        { "Authorization" => "Bearer #{token}" }
      end

      def bearer_token(auth)
        auth = normalize_auth(auth)
        env_key = auth[:token_env].to_s
        return ENV.fetch(env_key, "").to_s unless env_key.empty?

        auth[:token].to_s
      end

      def present?(value)
        !value.nil? && !value.to_s.empty?
      end

      def normalize_auth(auth)
        return {} if auth.nil?

        auth.to_h.transform_keys(&:to_sym)
      end
    end
  end
end
