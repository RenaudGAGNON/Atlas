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
        return false if auth.nil? || auth.empty?

        type = auth[:type].to_s.downcase
        return true if OAUTH_TYPES.include?(type)

        OAUTH_KEYS.any? { |key| present?(auth[key]) }
      end

      def request_headers(auth)
        return {} if auth.nil? || auth.empty? || oauth?(auth)

        token = bearer_token(auth)
        return {} if token.empty?

        { "Authorization" => "Bearer #{token}" }
      end

      def bearer_token(auth)
        env_key = auth[:token_env].to_s
        return ENV.fetch(env_key, "").to_s unless env_key.empty?

        auth[:token].to_s
      end

      def present?(value)
        !value.nil? && !value.to_s.empty?
      end
    end
  end
end
